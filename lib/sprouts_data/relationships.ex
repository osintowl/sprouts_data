defmodule SproutsData.Relationships do
  @moduledoc """
  Who knows whom: people connected between companies, who one person can reach,
  institutions two companies share, and relationship questions in plain words.

  **Guide:** [Companies and people](companies-and-people.md#relationships).

      SproutsData.Relationships.connections(client, %{
        companies: [%{value: "acme.com"}, %{value: "globex.com"}],
        connection_basis: "overlapping"
      })

  ## Company objects

  Wherever a company goes in, send
  `%{value: "acme.com", by: "auto" | "name" | "domain" | "li_url" | "id", people: %{country: [...], department: [...], seniority: [...]}}`.
  Only `value` is required. `people` narrows that side.

  ## Price

  Relationship pages: $0.02 up to 10 rows, then $0.01 per 10 rows. Shared institutions:
  $0.02 flat. An empty answer is free. Paged routes have `stream_*` twins.
  """

  import SproutsData.Resource

  @doc """
  People connected between companies, or through institutions (`POST /v1/relationships`).

  ## Params

    * `:companies`: up to 2 company objects.
    * `:connection_basis`: `"overlapping"` (default: at the same place at the same time) or
      `"shared"` (at the same place, at any time).
    * `:institution_type`: `"employment"` or `"education"`. Omit it for both.
    * `:relation`: `"between_companies"` (default) or `"via_institution"`, which uses
      `:institutions` (up to 10 of `%{value, by, kind: "company" | "school"}`) and
      `:institutions_combine` (`"any"` | `"all"`).
    * `:exclude_current`: leave out people at both companies now.
    * `:include_company_context`, `:query`, `:limit` (1-100), `:cursor`.

  ## Example

      SproutsData.Relationships.connections(client, %{
        companies: [%{value: "acme.com", people: %{department: ["Engineering"]}}, %{value: "globex.com"}],
        institution_type: "employment",
        limit: 25
      })
  """
  @spec connections(SproutsData.Client.t(), SproutsData.params(), keyword()) ::
          SproutsData.result()
  def connections(client, params, opts \\ []),
    do: billed(client, "/v1/relationships", params, opts)

  @doc "Streams `connections/3` across pages. Each page is billed."
  @spec stream_connections(SproutsData.Client.t(), SproutsData.params(), keyword()) ::
          Enumerable.t()
  def stream_connections(client, params, opts \\ []),
    do: body_stream(client, "/v1/relationships", params, opts, auto_idempotency: true)

  @doc """
  Who one person can reach at a target company (`POST /v1/relationships/reach`).

  ## Params

    * `:person`: `%{li_url: "linkedin.com/in/..."}`. Required.
    * `:target_company`: a company object. Required.
    * `:people`: narrows the people reached (`country`, `department`, `seniority`).
    * `:connection_basis`, `:institution_type`, `:limit`, `:cursor`: as in `connections/3`.

  ## Example

      SproutsData.Relationships.reach(client, %{
        person: %{li_url: "linkedin.com/in/jane-doe"},
        target_company: %{value: "globex.com"},
        people: %{seniority: ["VP", "C-Suite"]}
      })
  """
  @spec reach(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def reach(client, params, opts \\ []),
    do: billed(client, "/v1/relationships/reach", params, opts)

  @doc "Streams `reach/3` across pages. Each page is billed."
  @spec stream_reach(SproutsData.Client.t(), SproutsData.params(), keyword()) :: Enumerable.t()
  def stream_reach(client, params, opts \\ []),
    do: body_stream(client, "/v1/relationships/reach", params, opts, auto_idempotency: true)

  @doc """
  The employers and schools two companies' people share (`POST /v1/relationships/institutions`).
  $0.02 flat.

  Params: `:companies` (exactly 2 company objects, required), `:institution_type`,
  `:limit` (1-1000, default 200), `:min_people_per_side` (default 1), `:name_starts_with`.
  """
  @spec institutions(SproutsData.Client.t(), SproutsData.params(), keyword()) ::
          SproutsData.result()
  def institutions(client, params, opts \\ []),
    do: billed(client, "/v1/relationships/institutions", params, opts)

  @doc """
  Suggests employers and schools for a partly typed name, for autocomplete
  (`POST /v1/relationships/institutions/lookup`).

  Params: `:query` (1-200 chars, a partial word is enough, required), `:kind` (`"any"`,
  `"company"` or `"school"`), `:limit` (1-20).

      SproutsData.Relationships.institutions_lookup(client, %{query: "Stanf", kind: "school"})
  """
  @spec institutions_lookup(SproutsData.Client.t(), SproutsData.params(), keyword()) ::
          SproutsData.result()
  def institutions_lookup(client, params, opts \\ []),
    do: post(client, "/v1/relationships/institutions/lookup", params, opts)

  @doc """
  Answers a relationship question in plain words (`POST /v1/relationships/ask`).

  Params: `:query` (required), `:limit` (1-100), `:cursor`.

      SproutsData.Relationships.ask(client, %{query: "Who at Globex used to work at Acme?"})

  The question must name a company the API can resolve on each side. If it can't, the call
  fails with `422 relationship.anchor_not_found` (not charged) rather than answering a
  broader question. For "who at X used to work at Y", a person search with an
  `employment_history` filter is more dependable. See the
  [cookbook](cookbook.md#talent-flow-who-moved-from-company-a-to-company-b).
  """
  @spec ask(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def ask(client, params, opts \\ []), do: billed(client, "/v1/relationships/ask", params, opts)

  @doc "Streams `ask/3` across pages. Each page is billed."
  @spec stream_ask(SproutsData.Client.t(), SproutsData.params(), keyword()) :: Enumerable.t()
  def stream_ask(client, params, opts \\ []),
    do: body_stream(client, "/v1/relationships/ask", params, opts, auto_idempotency: true)

  defp billed(client, path, params, opts),
    do: post(client, path, params, opts, auto_idempotency: true)
end
