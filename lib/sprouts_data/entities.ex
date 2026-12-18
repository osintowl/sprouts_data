defmodule SproutsData.Entities do
  @moduledoc """
  Fetches full records for companies, people and documents, by id, domain, LinkedIn URL
  or name (`POST /v1/entities/*`).

  **Guide:** [Companies and people](companies-and-people.md#lookups).

      {:ok, page} = SproutsData.Entities.companies(client, ["acme.com", "globex.com"])

      for %{"found" => true, "matches" => [company | _]} <- page["results"], do: company

  Every function takes a body (`%{ids: [...], by: "domain"}`) or a bare list of values,
  which is sent as `%{ids: list}`.

  ## `by`

  | `by` | Reads each value as | Max values |
  | --- | --- | --- |
  | `"auto"` *(default)* | whatever it looks like | 50 |
  | `"id"` | an id from this API | 1,000 |
  | `"domain"` | a domain (companies) | 50 |
  | `"li_url"` | a LinkedIn URL | 50 |
  | `"name"` | a name; for people `%{name: ..., company: ...}` | 50 |

  ## Answer

  `"results"` holds one entry per value sent, hits first: `"id"` (the value as sent),
  `"found"`, `"matched_by"`, `"matches"` (records, each with `"match"`: `"exact"`,
  `"contains"` or `"fuzzy"`) and `"total"`.

  ## From a search row

  Search row ids aren't always lookup ids (people are looked up by LinkedIn URL). Use
  `follow/3`, which reads the row's `lookup_ref`.

  ## Price

  $0.01 per value found, however many records it shows. Free if your workspace unlocked
  it in the last 90 days. Misses are free.

  Scope: `dsp.entities.read`.
  """

  import SproutsData.Resource

  @kinds %{
    companies: "companies",
    people: "people",
    patents: "patents",
    trends: "trends",
    academic_reports: "academic-reports",
    news: "news",
    market_reports: "market-reports",
    fundings: "fundings",
    job_openings: "job-openings"
  }

  @type kind ::
          :companies
          | :people
          | :patents
          | :trends
          | :academic_reports
          | :news
          | :market_reports
          | :fundings
          | :job_openings

  @doc """
  The `kind` atoms `lookup/4` accepts:
  `:companies`, `:people`, `:patents`, `:trends`, `:academic_reports`, `:news`,
  `:market_reports`, `:fundings`, `:job_openings`.
  """
  def kinds, do: Map.keys(@kinds)

  @doc """
  Looks up records of `kind` (`POST /v1/entities/{kind}`). The named functions
  (`companies/3`, `people/3`, ...) call this.

  ## Examples

      SproutsData.Entities.lookup(client, :companies, ["acme.com"])
      SproutsData.Entities.lookup(client, :people, %{ids: ["linkedin.com/in/jane-doe"], by: "li_url"})
      SproutsData.Entities.lookup(client, :patents, %{ids: ["…"], by: "id"})

  Raises `ArgumentError` for an unknown `kind`.
  """
  @spec lookup(SproutsData.Client.t(), kind(), map() | keyword() | [term()], keyword()) ::
          {:ok, map()} | {:error, SproutsData.Error.t()}
  def lookup(client, kind, params, opts \\ []) do
    post(client, path(kind), wrap(params), opts, auto_idempotency: true)
  end

  @doc """
  Streams the result entries of a lookup across pages. Lookups that match many records
  (by `name`, say) page with `cursor` like a search.
  """
  @spec stream(SproutsData.Client.t(), kind(), SproutsData.params() | [term()], keyword()) ::
          Enumerable.t()
  def stream(client, kind, params, opts \\ []) do
    body_stream(client, path(kind), wrap(params), opts, auto_idempotency: true)
  end

  for {fun, _} <- @kinds do
    @doc "`POST /v1/entities/#{Map.fetch!(@kinds, fun)}`. See `lookup/4`."
    @spec unquote(fun)(SproutsData.Client.t(), SproutsData.params() | [term()], keyword()) ::
            SproutsData.result()
    def unquote(fun)(client, params, opts \\ []), do: lookup(client, unquote(fun), params, opts)
  end

  @doc """
  Fetches the full record behind a search result, using its `lookup_ref`
  (`%{"by" => ..., "id" => ..., "route" => "/v1/entities/..."}`).

  Search result `id`s are not always lookup ids (people are looked up by LinkedIn URL),
  so prefer this over passing `row["id"]` to `people/3`.

      {:ok, page} = SproutsData.Search.search(client, %{category: "person", query: "..."})
      {:ok, record} = SproutsData.Entities.follow(client, hd(page["results"]))
  """
  @spec follow(SproutsData.Client.t(), map(), keyword()) :: SproutsData.result()
  def follow(client, row_or_ref, opts \\ [])

  def follow(client, %{"lookup_ref" => %{} = ref}, opts), do: follow(client, ref, opts)

  def follow(client, %{"route" => "/v1/entities/" <> _ = route, "by" => by, "id" => id}, opts) do
    post(client, route, %{ids: [id], by: by}, opts, auto_idempotency: true)
  end

  def follow(_client, other, _opts) do
    raise ArgumentError,
          "expected a search row with a lookup_ref, got: #{inspect(other, limit: 5)}"
  end

  defp path(kind) do
    case Map.fetch(@kinds, kind) do
      {:ok, slug} ->
        "/v1/entities/#{slug}"

      :error ->
        raise ArgumentError,
              "unknown entity kind #{inspect(kind)}; use one of #{inspect(kinds())}"
    end
  end

  defp wrap(ids) when is_list(ids) and ids != [] do
    if Keyword.keyword?(ids), do: ids, else: %{ids: ids}
  end

  defp wrap(params), do: params
end
