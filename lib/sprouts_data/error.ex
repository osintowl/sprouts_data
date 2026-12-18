defmodule SproutsData.Error do
  @moduledoc """
  An error from the SproutsData API (RFC 9457 problem details) or from the SDK itself.

  Branch on `:code` (e.g. `"credits.insufficient"`, `"quota.burst_exceeded"`), never on
  `:detail`. SDK-side failures use codes prefixed with `sdk.`:

    * `"sdk.transport"` - the request never got an HTTP answer (`:reason` holds the cause)
    * `"sdk.timeout"` - an `await_*` helper gave up waiting
    * `"sdk.decode"` - the answer could not be decoded
  """

  defexception [
    :status,
    :code,
    :type,
    :title,
    :detail,
    :instance,
    :request_id,
    :next_step,
    :errors,
    :extra,
    :retry_after_ms,
    :reason,
    :body,
    retryable?: false
  ]

  @type t :: %__MODULE__{
          status: non_neg_integer() | nil,
          code: String.t() | nil,
          type: String.t() | nil,
          title: String.t() | nil,
          detail: String.t() | nil,
          instance: String.t() | nil,
          request_id: String.t() | nil,
          next_step: term(),
          errors: [map()] | nil,
          extra: map() | nil,
          retry_after_ms: non_neg_integer() | nil,
          reason: term(),
          body: term(),
          retryable?: boolean()
        }

  @retryable_statuses [429, 500, 502, 503, 504]

  @impl true
  def message(%__MODULE__{} = e) do
    head = Enum.reject([e.status && "HTTP #{e.status}", e.code], &is_nil/1) |> Enum.join(" ")
    text = e.detail || e.title || (e.reason && inspect(e.reason)) || "request failed"
    rid = if e.request_id, do: " (request_id: #{e.request_id})", else: ""
    String.trim("#{head}: #{text}#{rid}", ": ")
  end

  @doc false
  def from_response(status, headers, body) do
    problem = if is_map(body), do: body, else: %{}

    %__MODULE__{
      status: status,
      code: problem["code"] || default_code(status),
      type: problem["type"],
      title: problem["title"],
      detail: problem["detail"] || ((is_binary(body) and body != "") && body) || nil,
      instance: problem["instance"],
      request_id: problem["request_id"] || header(headers, "x-request-id"),
      next_step: problem["next_step"],
      errors: problem["errors"],
      extra: problem["extra"],
      retry_after_ms: retry_after_ms(headers, problem["extra"]),
      body: body,
      retryable?: status in @retryable_statuses
    }
  end

  @doc false
  def transport(reason) do
    %__MODULE__{code: "sdk.transport", reason: reason, retryable?: true}
  end

  @doc false
  def sdk(code, detail, fields \\ []) do
    struct!(%__MODULE__{code: code, detail: detail}, fields)
  end

  defp default_code(status) when status >= 500, do: "service.unavailable"
  defp default_code(_), do: "request.invalid"

  defp header(headers, name) do
    case Map.get(headers, name) do
      [value | _] -> value
      value when is_binary(value) -> value
      _ -> nil
    end
  end

  defp retry_after_ms(headers, extra) do
    with nil <- parse_seconds(header(headers, "retry-after")),
         nil <- parse_seconds(extra && extra["retry_after"]) do
      nil
    end
  end

  defp parse_seconds(nil), do: nil
  defp parse_seconds(n) when is_number(n), do: round(n * 1000)

  defp parse_seconds(s) when is_binary(s) do
    case Float.parse(String.trim(s)) do
      {n, ""} -> round(n * 1000)
      _ -> nil
    end
  end

  defp parse_seconds(_), do: nil
end
