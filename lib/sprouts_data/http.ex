defmodule SproutsData.HTTP do
  @moduledoc """
  Low-level request function used by every resource module.

  You normally don't call this directly, but it is public for endpoints the SDK does not
  wrap yet:

      SproutsData.HTTP.request(client, :post, "/v1/search", json: %{query: "..."})

  ## Per-request options

    * `:json` - request body (encoded as JSON)
    * `:params` - query string (nil values are dropped)
    * `:headers` - extra headers
    * `:idempotency_key` - sent as `Idempotency-Key`
    * `:request_id` - sent as `X-Request-Id`
    * `:timeout_ms` - sent as `X-Request-Timeout-Ms` (overrides the client default)
    * `:max_retries` - overrides the client's retry count for this call
    * `:raw` - return a `SproutsData.Response` (status, headers, body) instead of the body

  ## Retries

  The SDK never retries in a way that could start or charge something twice:

    * 429 and 503 are always retried: the API guarantees nothing ran.
    * 500, 502, 504 and transport errors are retried only when the call is safe to repeat:
      `GET`/`PUT`/`DELETE`, calls sent with an `Idempotency-Key`, or calls the resource
      module marked idempotent (cancels).
    * `Retry-After` is honored; without it the delay is exponential with jitter.
  """

  alias SproutsData.{Client, Error, Response}

  @safe_methods [:get, :head, :put, :delete]
  @always_retry [429, 503]

  @type result :: {:ok, term()} | {:error, Error.t()}

  @doc false
  # Internal flags set by resource modules (not for end users):
  #   :auto_idempotency - generate a key when the caller gave none
  #   :idempotent       - safe to retry on 5xx/transport errors even without a key
  #   :decode           - :json (default) | :binary
  @spec request(Client.t(), atom(), String.t(), keyword()) :: result()
  def request(%Client{} = client, method, path, opts \\ []) do
    opts = maybe_put_idempotency_key(client, opts)
    req = build(client, method, path, opts)
    max = Keyword.get(opts, :max_retries, client.max_retries)
    safe? = method in @safe_methods or opts[:idempotent] == true or opts[:idempotency_key] != nil

    do_request(req, client, opts, safe?, 0, max)
  end

  @doc false
  @spec build(Client.t(), atom(), String.t(), keyword()) :: Req.Request.t()
  def build(%Client{} = client, method, path, opts) do
    headers =
      [
        {"x-api-key", client.api_key},
        {"accept", Keyword.get(opts, :accept, "application/json")},
        {"user-agent", "sprouts_data-elixir/#{version()}"}
      ]
      |> put_header("idempotency-key", opts[:idempotency_key])
      |> put_header("x-request-id", opts[:request_id])
      |> put_header("x-request-timeout-ms", opts[:timeout_ms] || client.request_timeout_ms)
      |> Kernel.++(Keyword.get(opts, :headers, []))

    base = [
      method: method,
      base_url: client.base_url,
      url: path,
      headers: headers,
      receive_timeout: client.receive_timeout,
      retry: false,
      decode_body: false
    ]

    base =
      base
      |> maybe_put(:json, opts[:json])
      |> maybe_put(:params, compact(opts[:params]))
      |> maybe_put(:into, opts[:into])

    Req.new(Keyword.merge(base, client.req_options))
  end

  defp do_request(req, client, opts, safe?, attempt, max) do
    case Req.request(req) do
      {:ok, %Req.Response{status: status} = resp} when status in 200..299 ->
        decode_success(resp, opts)

      {:ok, %Req.Response{} = resp} ->
        error = Error.from_response(resp.status, resp.headers, decode_body(resp))

        if retry?(error, safe?, attempt, max) do
          sleep_and_retry(req, client, opts, safe?, attempt, max, error)
        else
          {:error, error}
        end

      {:error, exception} ->
        error = Error.transport(exception)

        if safe? and attempt < max do
          sleep_and_retry(req, client, opts, safe?, attempt, max, error)
        else
          {:error, error}
        end
    end
  end

  defp retry?(%Error{status: status}, _safe?, attempt, max)
       when status in @always_retry and attempt < max,
       do: true

  defp retry?(%Error{retryable?: true}, true, attempt, max) when attempt < max, do: true
  defp retry?(_, _, _, _), do: false

  defp sleep_and_retry(req, client, opts, safe?, attempt, max, error) do
    delay = error.retry_after_ms || backoff(client.retry_base_delay_ms, attempt)

    if delay > client.max_retry_delay_ms do
      {:error, error}
    else
      Process.sleep(delay)
      do_request(req, client, opts, safe?, attempt + 1, max)
    end
  end

  defp backoff(base, attempt) do
    exp = base * Integer.pow(2, attempt)
    exp + :rand.uniform(max(div(exp, 2), 1))
  end

  defp decode_success(resp, opts) do
    body =
      case Keyword.get(opts, :decode, :json) do
        :binary -> resp.body
        :json -> decode_body(resp)
      end

    case body do
      {:decode_error, raw} ->
        {:error,
         Error.sdk("sdk.decode", "could not decode JSON answer",
           status: resp.status,
           body: raw,
           request_id: request_id(resp)
         )}

      body ->
        if opts[:raw] do
          {:ok,
           %Response{
             status: resp.status,
             headers: resp.headers,
             body: body,
             request_id: request_id(resp)
           }}
        else
          {:ok, body}
        end
    end
  end

  @doc false
  def decode_body(%Req.Response{body: body} = resp) when is_binary(body) do
    json? =
      resp
      |> Req.Response.get_header("content-type")
      |> Enum.any?(&String.contains?(&1, "json"))

    cond do
      body == "" -> nil
      json? -> decode_json(body)
      true -> body
    end
  end

  def decode_body(%Req.Response{body: body}), do: body

  defp decode_json(body) do
    case Jason.decode(body) do
      {:ok, decoded} -> decoded
      {:error, _} -> {:decode_error, body}
    end
  end

  @doc false
  def request_id(resp) do
    case Req.Response.get_header(resp, "x-request-id") do
      [id | _] -> id
      [] -> nil
    end
  end

  @doc false
  def compact(nil), do: nil

  def compact(params) when is_map(params) or is_list(params) do
    params |> Enum.reject(fn {_k, v} -> is_nil(v) end) |> Map.new()
  end

  @doc "Returns a fresh idempotency key valid for every SproutsData route (`sdk-` + 32 hex chars)."
  @spec idempotency_key() :: String.t()
  def idempotency_key do
    "sdk-" <> Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
  end

  @doc false
  def path_segment(value) do
    value |> to_string() |> URI.encode(&URI.char_unreserved?/1)
  end

  defp maybe_put_idempotency_key(client, opts) do
    cond do
      opts[:idempotency_key] ->
        opts

      opts[:auto_idempotency] && client.auto_idempotency ->
        Keyword.put(opts, :idempotency_key, idempotency_key())

      true ->
        opts
    end
  end

  defp put_header(headers, _name, nil), do: headers
  defp put_header(headers, name, value), do: headers ++ [{name, to_string(value)}]

  defp maybe_put(kw, _key, nil), do: kw
  defp maybe_put(kw, key, value), do: Keyword.put(kw, key, value)

  defp version do
    case :application.get_key(:sprouts_data, :vsn) do
      {:ok, vsn} -> to_string(vsn)
      _ -> "dev"
    end
  end
end
