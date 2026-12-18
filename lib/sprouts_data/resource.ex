defmodule SproutsData.Resource do
  @moduledoc false
  # Shared plumbing for resource modules.

  alias SproutsData.{HTTP, Paginator}

  def get(client, path, params, opts) do
    HTTP.request(client, :get, path, Keyword.put(opts, :params, normalize(params)))
  end

  def post(client, path, body, opts, flags \\ []) do
    HTTP.request(
      client,
      :post,
      path,
      opts |> Keyword.merge(flags) |> Keyword.put(:json, normalize(body))
    )
  end

  def put(client, path, body, opts) do
    HTTP.request(client, :put, path, Keyword.put(opts, :json, normalize(body)))
  end

  def patch(client, path, body, opts) do
    HTTP.request(
      client,
      :patch,
      path,
      Keyword.merge(opts, json: normalize(body), idempotent: true)
    )
  end

  def delete(client, path, body, opts) do
    opts = if body, do: Keyword.put(opts, :json, normalize(body)), else: opts
    HTTP.request(client, :delete, path, opts)
  end

  @doc "Streams a body-paged POST route: the same body is resent with `cursor` set."
  def body_stream(client, path, body, opts, flags \\ []) do
    body = normalize(body)

    Paginator.stream(fn cursor ->
      body = if cursor, do: put_param(body, :cursor, cursor), else: body
      # Each page is its own request, so each needs its own idempotency key.
      post(client, path, body, Keyword.delete(opts, :idempotency_key), flags)
    end)
  end

  @doc "Streams a query-paged GET route."
  def query_stream(client, path, params, opts, stream_opts \\ []) do
    params = normalize(params)

    Paginator.stream(
      fn cursor ->
        params = if cursor, do: put_param(params, :cursor, cursor), else: params
        get(client, path, params, opts)
      end,
      stream_opts
    )
  end

  def seg(value), do: HTTP.path_segment(value)

  # Bodies may be maps or keyword lists, with atom or string keys.
  def normalize(nil), do: nil
  def normalize(body) when is_map(body), do: body
  def normalize([]), do: %{}

  def normalize(body) when is_list(body) do
    if Keyword.keyword?(body), do: Map.new(body), else: body
  end

  # Set a key, replacing whichever key style (atom or string) the caller used.
  def put_param(map, key, value) when is_atom(key) do
    map
    |> Map.delete(Atom.to_string(key))
    |> Map.delete(key)
    |> Map.put(key, value)
  end
end
