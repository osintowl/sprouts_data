defmodule SproutsData.Credits do
  @moduledoc """
  The workspace's balance, live price quotes and credit history.

  **Guide:** [Errors, retries and billing](errors-retries-and-billing.md#billing).

      {:ok, %{"balance_usd" => balance, "available_usd" => available}} = SproutsData.Credits.get(client)
      {:ok, %{"usd" => usd}} = SproutsData.Credits.quote(client, %{operation: "agent_run", effort: "standard"})

  Amounts are exact US-dollar decimal strings. Funds can be added only in the dashboard,
  not through the API. All three routes are free.

  Scope: `dsp.usage.read`.
  """

  import SproutsData.Resource

  @doc """
  The workspace's balance (`GET /v1/credits`).

  The answer has `balance_usd`, `available_usd` (balance minus amounts reserved by running
  work), `reserved_usd`, `debt_usd`, `status`, `has_paid` and `rate_card`.
  """
  @spec get(SproutsData.Client.t(), keyword()) :: SproutsData.result()
  def get(client, opts \\ []), do: SproutsData.Resource.get(client, "/v1/credits", %{}, opts)

  @doc """
  What a call would cost, from the live price list (`POST /v1/credits/quote`). Free.

  ## Params

    * `:operation`: `"search"`, `"search_auto"`, `"similar"`, `"relationships"`,
      `"institutions"`, `"lookup"`, `"org_chart"`, `"agent_run"` or `"enrichment"`. Required.
    * `:effort`: required for `"agent_run"` (`quick` … `maximum`, or `auto`).
    * `:fields`: enrichment only (`"EMAIL"`, `"PHONE"`, `"DOMAIN"`, `"LINKEDIN_URL"`).
    * `:rows`: default 10. Means rows on the page for paged operations (≤100), records
      found for `lookup` (≤1,000), and records for `enrichment` with `fields` (≤10,000).
      Ignored for flat operations and agent runs.
    * `:start`: rows already paid for. Only the rows beyond them are priced.

  The answer has `usd`, `basis` (`"page"`, `"call"`, `"records"`, `"run"`, ...),
  `covered` (whether the balance covers it), `available_usd` and `rate_card`.
  Enrichment quotes above $300 are refused.

  ## Examples

      SproutsData.Credits.quote(client, %{operation: "search", rows: 100})
      SproutsData.Credits.quote(client, %{operation: "agent_run", effort: "detailed"})
      SproutsData.Credits.quote(client, %{operation: "enrichment", fields: ["EMAIL"], rows: 2_000})
  """
  @spec quote(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def quote(client, params, opts \\ []),
    do: post(client, "/v1/credits/quote", params, opts, idempotent: true)

  @doc """
  One page of the workspace's credit history, newest first (`GET /v1/credits/transactions`).
  Query: `cursor`, `limit` (1-100, default 50).
  """
  @spec transactions(SproutsData.Client.t(), SproutsData.params(), keyword()) ::
          SproutsData.result()
  def transactions(client, params \\ %{}, opts \\ []),
    do: SproutsData.Resource.get(client, "/v1/credits/transactions", params, opts)

  @doc "Streams the whole credit history, newest first."
  @spec stream_transactions(SproutsData.Client.t(), SproutsData.params(), keyword()) ::
          Enumerable.t()
  def stream_transactions(client, params \\ %{}, opts \\ []),
    do: query_stream(client, "/v1/credits/transactions", params, opts)
end
