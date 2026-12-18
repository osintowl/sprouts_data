defmodule SproutsData do
  @moduledoc """
  Elixir client for the [SproutsData API](https://dashboard.sproutsdata.ai/docs/api-reference/introduction).

      client = SproutsData.new()

      {:ok, page} =
        SproutsData.Search.search(client, %{category: "company", query: "payments companies in Germany"})

      SproutsData.charged_usd(page)   #=> "0.00595"

  New here? Start with [Getting started](getting-started.md).

  ## Conventions

    * Every call returns `{:ok, body}`, the decoded JSON with string keys, or
      `{:error, %SproutsData.Error{}}`. Branch on `error.code`.
    * Params are maps or keyword lists, with atom or string keys, using the API's own field
      names.
    * The last argument is always request options: `idempotency_key:`, `request_id:`,
      `timeout_ms:`, `max_retries:`, `raw: true`, `headers:`.
    * Paged routes have `stream*` twins that fetch pages lazily. On billed routes each page
      is charged, so bound them with `Enum.take/2`.
    * Retries are automatic and never charge twice. See
      [Errors, retries and billing](errors-retries-and-billing.md).

  ## Modules

  | Module | Covers |
  | --- | --- |
  | `SproutsData.Search` | search, filter values, sorts, coverage |
  | `SproutsData.Similar` | similar companies |
  | `SproutsData.Entities` | company, people and document lookups |
  | `SproutsData.Relationships` | connections, reach, shared institutions, questions |
  | `SproutsData.OrgChart` | org charts, departments, locations, people, taxonomy |
  | `SproutsData.Agents` | research agent runs, live events, results |
  | `SproutsData.Enrichment` | email/phone enrichment, lookups and jobs |
  | `SproutsData.Lists` | saved lists |
  | `SproutsData.Exports` | CSV exports |
  | `SproutsData.Credits` | balance, price quotes, transactions |
  | `SproutsData.Usage` | usage history and metrics |
  | `SproutsData.Feedback` | reports and votes |
  | `SproutsData.Tools` | the Endpoints catalog and runs |
  | `SproutsData.HTTP` | any route, for anything not wrapped yet |
  | `SproutsData.Jido` | Jido actions, plugin and LLM tools (when `:jido` is present) |

  > #### Every key is live {: .warning}
  >
  > SproutsData has no test keys: every call spends real money. Price things first with
  > `SproutsData.Credits.quote/3`.
  """

  @typedoc """
  A request body or query: a map or keyword list, with atom or string keys, using the
  API's own field names.
  """
  @type params :: map() | keyword()

  @typedoc """
  What every non-streaming call returns: the decoded JSON body (string keys), or an error.
  A few routes answer with no body (`{:ok, nil}`), and `raw: true` returns a
  `SproutsData.Response`.
  """
  @type result :: {:ok, map() | nil | SproutsData.Response.t()} | {:error, SproutsData.Error.t()}

  @doc """
  Builds a client. See `SproutsData.Client` for the options.

  The key comes from `:api_key`, then `config :sprouts_data, api_key: ...`, then the
  `SPROUTS_API_KEY` environment variable. Raises `ArgumentError` if none is set.

      client = SproutsData.new()
      client = SproutsData.new(api_key: "sk_dsp_live_…", max_retries: 4)
  """
  @spec new(keyword()) :: SproutsData.Client.t()
  defdelegate new(opts \\ []), to: SproutsData.Client

  @doc """
  What a call cost, from its answer's `meta.charged_usd` (a decimal string), or `nil` if
  the answer doesn't say. A cached idempotent retry reports `"0"`.

      SproutsData.charged_usd(page)   #=> "0.005"
  """
  @spec charged_usd(map()) :: String.t() | nil
  def charged_usd(%{"meta" => %{"charged_usd" => usd}}), do: usd
  def charged_usd(_), do: nil

  @doc "The balance left after a call, from its answer's `meta.balance_usd`, or `nil`."
  @spec balance_usd(map()) :: String.t() | nil
  def balance_usd(%{"meta" => %{"balance_usd" => usd}}), do: usd
  def balance_usd(_), do: nil
end
