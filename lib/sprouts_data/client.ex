defmodule SproutsData.Client do
  @moduledoc """
  Connection settings for the SproutsData API.

  Build one with `SproutsData.new/1` (or `SproutsData.Client.new/1`) and pass it as
  the first argument to every resource function.

  ## Options

    * `:api_key` - the `sk_dsp_live_…` key. Falls back to
      `config :sprouts_data, api_key: ...`, then the `SPROUTS_API_KEY` env var.
    * `:base_url` - defaults to `"https://api.sproutsdata.ai"`.
    * `:max_retries` - retries for retryable failures (default `2`). See `SproutsData.HTTP`.
    * `:retry_base_delay_ms` - first back-off delay when no `Retry-After` is given (default `500`).
    * `:max_retry_delay_ms` - never sleep longer than this for one retry (default `30_000`);
      a larger `Retry-After` is returned as an error instead of waited out.
    * `:receive_timeout` - socket receive timeout in ms (default `30_000`; the API's own
      budget is 25 s).
    * `:request_timeout_ms` - sent as `X-Request-Timeout-Ms` to shorten the server budget.
    * `:auto_idempotency` - generate an `Idempotency-Key` for billed reads and other
      key-aware POSTs when none is given, so SDK retries are never charged twice (default `true`).
    * `:req_options` - extra options merged into every `Req` request. For tests, pass a
      `Req.Test` plug: `req_options: [plug: {Req.Test, MyStub}]`. See
      [Testing your code](testing.md).

  Every option also works as application config:

      config :sprouts_data,
        api_key: System.fetch_env!("SPROUTS_API_KEY"),
        max_retries: 4,
        receive_timeout: 60_000
  """

  @default_base_url "https://api.sproutsdata.ai"

  @enforce_keys [:api_key]
  defstruct api_key: nil,
            base_url: @default_base_url,
            max_retries: 2,
            retry_base_delay_ms: 500,
            max_retry_delay_ms: 30_000,
            receive_timeout: 30_000,
            request_timeout_ms: nil,
            auto_idempotency: true,
            req_options: []

  @type t :: %__MODULE__{
          api_key: String.t(),
          base_url: String.t(),
          max_retries: non_neg_integer(),
          retry_base_delay_ms: non_neg_integer(),
          max_retry_delay_ms: non_neg_integer(),
          receive_timeout: timeout(),
          request_timeout_ms: pos_integer() | nil,
          auto_idempotency: boolean(),
          req_options: keyword()
        }

  @doc "Builds a client. Raises `ArgumentError` when no API key can be found."
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    app_opts = Application.get_all_env(:sprouts_data)
    opts = Keyword.merge(app_opts, opts)

    api_key = opts[:api_key] || System.get_env("SPROUTS_API_KEY")

    if api_key in [nil, ""] do
      raise ArgumentError,
            "no SproutsData API key: pass :api_key, set config :sprouts_data, api_key: ..., " <>
              "or export SPROUTS_API_KEY"
    end

    fields =
      opts
      |> Keyword.take(Map.keys(%__MODULE__{api_key: ""}) -- [:__struct__])
      |> Keyword.put(:api_key, api_key)

    struct!(__MODULE__, fields)
  end

  defimpl Inspect do
    def inspect(client, opts) do
      masked = String.slice(client.api_key, 0, 12) <> "…"

      Inspect.Algebra.concat([
        "#SproutsData.Client<",
        Inspect.Algebra.to_doc(%{base_url: client.base_url, api_key: masked}, opts),
        ">"
      ])
    end
  end
end
