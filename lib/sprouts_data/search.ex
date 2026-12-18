defmodule SproutsData.Search do
  @moduledoc """
  Search companies, people and documents (`POST /v1/search`), and discover the filter
  values, sort fields and coverage a search can use.

  **Guide:** [Searching](searching.md) covers categories, modes, filters, reading results
  and paging in depth.

      {:ok, page} =
        SproutsData.Search.search(client, %{
          category: "company",
          query: "payments companies in Germany",
          limit: 10
        })

      Enum.map(page["results"], & &1["domain"])

  ## Categories

  `"auto"` (the default: the engine decides), `"company"`, `"person"`, `"patent"`,
  `"academic_report"`, `"news_article"`, `"market_report"`, `"trend"`, `"funding_round"`,
  `"job_opening"`.

  ## Price

  Billed per page. `mode: "auto"` (default) costs $0.00595 up to 10 rows, then $0.00085 a
  row. `mode: "fast"` costs $0.005, then $0.0008 a row, and needs an explicit category. An
  empty page is free. The filter-value, sort and coverage routes are free.

  Scope: `dsp.search.read`.
  """

  import SproutsData.Resource

  @doc """
  Runs one search and returns one page (`POST /v1/search`).

  ## Params

    * `:query`: plain-language query, 1-2000 chars. Required for category `"auto"`.
    * `:category`: see the module doc. Defaults to `"auto"`.
    * `:mode`: `"auto"` (default; parses the query into filters) or `"fast"`.
    * `:filters`: structured filters for the category (not for `"auto"`).
    * `:sort`: up to 3 of `%{field: ..., direction: "asc" | "desc"}`. Fields come from `sorts/3`.
    * `:fields`: columns to return (default all). Doesn't change the price.
    * `:limit`: rows per page, 1-100 (default 10).
    * `:cursor`: `next_cursor` from the previous page, with an otherwise identical body.
    * `:lock_filters`: `true` stops the parser adding filters of its own.
    * company/person only: `:include_domains`, `:exclude_domains`, `:keyword_query`,
      `:partial_matches` (default `true`).

  ## Answer

  A map with `"results"`, `"total"`, `"total_is_estimate"`, `"total_exact"`
  (company/person), `"has_more"`, `"next_cursor"`, `"resolved_search"` (how the query was
  read), `"suggestion"`, `"degradation"` and `"meta"` (with `"charged_usd"`).

  ## Examples

      # Plain language
      SproutsData.Search.search(client, %{query: "fintech startups in Berlin"})

      # Structured filters, cheapest mode
      SproutsData.Search.search(client, %{
        category: "company",
        mode: "fast",
        filters: %{
          industry: %{include: ["Finance"]},
          employee_count: %{gte: 200, lte: 5_000},
          geo: %{places: [%{value: "germany", level: "country"}]}
        },
        sort: [%{field: "employee_count", direction: "desc"}],
        limit: 50
      })

      # People, then each one's full record
      {:ok, page} = SproutsData.Search.search(client, %{category: "person", query: "CFOs at Series B SaaS companies"})
      Enum.map(page["results"], &SproutsData.Entities.follow(client, &1))

  Billed searches get an automatic `Idempotency-Key`, so retries are charged once. Pass
  `idempotency_key:` to make your own retries free too.
  """
  @spec search(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def search(client, params, opts \\ []) do
    post(client, "/v1/search", params, opts, auto_idempotency: true)
  end

  @doc """
  Streams the rows of a search, fetching pages lazily (`POST /v1/search` with `cursor`).

  Takes the same params as `search/3`. Each page is a separate, billed request, so bound
  the stream with `Enum.take/2`. A failed page raises `SproutsData.Error`.

      client
      |> SproutsData.Search.stream(%{category: "company", query: "dental practice software", limit: 100})
      |> Stream.map(& &1["domain"])
      |> Enum.take(250)   # 3 pages

  Cursors expire after 24 hours, and paging stops at a depth of 10,000 rows.
  """
  @spec stream(SproutsData.Client.t(), SproutsData.params(), keyword()) :: Enumerable.t()
  def stream(client, params, opts \\ []) do
    body_stream(client, "/v1/search", params, opts, auto_idempotency: true)
  end

  @doc """
  Lists the values a company or person filter can take (`GET /v1/search/filters/{name}`).
  Free.

  `name` is any company or person filter except `geo`. For places, use `"country"`,
  `"state"`, `"city"` or `"region"`, then send each value in `geo.places[].value` with the
  matching `level`.

  ## Params

    * `:search`: case-insensitive substring
    * `:page`: 1-indexed, 20 values a page
    * `:parent`, `:level` (`"parents"` | `"children"`): for two-level filters such as `industry`

  ## Examples

      {:ok, %{"values" => ["Finance" | _]}} = SproutsData.Search.filter_values(client, "industry", %{search: "financ"})
      {:ok, %{"values" => ["germany"]}} = SproutsData.Search.filter_values(client, "country", %{search: "germ"})
  """
  @spec filter_values(SproutsData.Client.t(), String.t(), SproutsData.params(), keyword()) ::
          SproutsData.result()
  def filter_values(client, name, params \\ %{}, opts \\ []) do
    get(client, "/v1/search/filters/#{seg(name)}", params, opts)
  end

  @doc """
  Lists the values a document category's filter can take
  (`GET /v1/search/filters/{category}/{name}`). Free.

  Takes `:search` and `:page`, as in `filter_values/4`.

      SproutsData.Search.document_filter_values(client, "patent", "offices")
  """
  @spec document_filter_values(
          SproutsData.Client.t(),
          String.t(),
          String.t(),
          SproutsData.params(),
          keyword()
        ) :: SproutsData.result()
  def document_filter_values(client, category, name, params \\ %{}, opts \\ []) do
    get(client, "/v1/search/filters/#{seg(category)}/#{seg(name)}", params, opts)
  end

  @doc """
  Lists the fields a search in `category` can be sorted by (`GET /v1/sorts/{category}`). Free.

      {:ok, %{"sorts" => sorts, "directions" => directions}} = SproutsData.Search.sorts(client, "company")
  """
  @spec sorts(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def sorts(client, category, opts \\ []) do
    get(client, "/v1/sorts/#{seg(category)}", %{}, opts)
  end

  @doc """
  Reports what the index holds, per corpus, and how fresh it is (`GET /v1/coverage`). Free.

  The answer has `"segments"`, `"not_in_index"`, `"as_of"` and `"degradation"`.
  """
  @spec coverage(SproutsData.Client.t(), keyword()) :: SproutsData.result()
  def coverage(client, opts \\ []) do
    get(client, "/v1/coverage", %{}, opts)
  end
end
