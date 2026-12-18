# Searching

`SproutsData.Search.search/3` (`POST /v1/search`) is the core of SproutsData. It searches
one index of companies and people, plus seven document corpora, from a plain-language
query, structured filters, or both.

## Categories

| `category` | Searches | Typical use |
| --- | --- | --- |
| `"auto"` *(default)* | whatever the query is about | quick questions, LLM tools |
| `"company"` | companies | account lists, market maps |
| `"person"` | people | prospect lists, talent mapping |
| `"patent"` | patents | IP landscape |
| `"academic_report"` | papers | research signals |
| `"news_article"` | news | events, announcements |
| `"market_report"` | market reports | market sizing |
| `"trend"` | trends | emerging topics |
| `"funding_round"` | funding rounds | investment activity |
| `"job_opening"` | job postings | hiring signals |

```elixir
{:ok, page} = SproutsData.Search.search(client, %{query: "fintech startups in Berlin"})
# category "auto": the engine decides what the query is about
```

## Modes and price

| `mode` | Price | Notes |
| --- | --- | --- |
| `"auto"` *(default)* | $0.00595 up to 10 rows, then $0.00085 a row | Plans the query and parses it into filters |
| `"fast"` | $0.005 up to 10 rows, then $0.0008 a row | **Needs an explicit `category`** |

An empty answer is free.

> #### `fast` needs a category {: .warning}
>
> A search with no `category` (or `category: "auto"`) runs only in `auto` mode. Sending
> `mode: "fast"` with it fails with `422 request.invalid`.

## Plain language vs filters

### Let the engine parse the query

In `auto` mode the engine turns the sentence into structured filters. **Always check what
it understood** in `resolved_search`:

```elixir
{:ok, page} =
  SproutsData.Search.search(client, %{
    category: "person",
    query: "people currently at Globex who previously worked at Acme",
    limit: 25
  })

page["resolved_search"]["filters_source"]   #=> "parser"
page["resolved_search"]["filters"]
#=> %{
#     "company" => %{"include" => [%{"value" => "linkedin.com/company/globex"}]},
#     "employment_history" => %{"employment_groups" => [%{"company" => ["linkedin.com/company/acme"]}]}
#   }
```

Other fields in `resolved_search` worth showing users: `read_as` (how phrases were read),
`anchor_matches` (which companies a name resolved to, and alternatives), `conflicts`, and
`sparse_filters` (filters few records have data for).

### Send structured filters

Once you know the filters you want, send them yourself. That's deterministic and doesn't
depend on how a sentence gets parsed:

```elixir
SproutsData.Search.search(client, %{
  category: "company",
  filters: %{
    industry: %{include: ["Finance"]},
    employee_count: %{gte: 200, lte: 5_000},
    geo: %{places: [%{value: "germany", level: "country"}]},
    last_funding_date: %{preset: "last_year"}
  },
  sort: [%{field: "employee_count", direction: "desc"}],
  limit: 50
})
```

`filters_source` in the answer is then `"caller"`. (This exact search was checked against
the live API.) Send both `query` and `filters` and
it's `"caller+parser"`. Set `lock_filters: true` to stop the parser adding filters of its
own.

> #### Filter shapes {: .info}
>
> The API documents filter *names* per category (see the
> [search reference](https://dashboard.sproutsdata.ai/docs/agents/api-reference/search)).
> The broad shapes:
>
> * **terms** (`industry`, `technology`, `seniority`, ...): `%{include: [...], exclude: [...], match_all: bool}`
> * **entities** (`company`, `investors`): `%{include: [%{value: "acme.com"}], exclude: [...]}`
> * **ranges** (`employee_count`, `revenue`, `founded_year`, ...): `%{gte: n, lte: n}`
> * **dates** (`last_funding_date`, `hiring_recency`, ...): `%{gte: "2025-01-01"}` or `%{preset: "last_90_days"}`
> * **free text** (`title`, `person`, `hiring_role`): `%{include: [...], exact: false}`
> * **work history** (`employment_history`): `%{groups: [%{company: %{include: [%{value: "..."}]}}]}`

> #### `resolved_search` is not always valid input {: .warning}
>
> `resolved_search["filters"]` shows *what* the engine applied, but not always in the shape
> the request accepts. For example, the parser reports
> `employment_history: %{"employment_groups" => [%{"company" => [...]}]}`, while a request
> must send `employment_history: %{groups: [%{company: %{include: [%{value: ...}]}}]}`.
> Use it to learn which filters and values apply, then check the request shape. A wrong
> shape fails with `422 request.invalid`, and `error.errors` names the exact field
> (`loc`) and what it expected (`msg`), so a mistake costs nothing.

### Allowed filter values

Term filters take fixed values. List them (free) with `filter_values/4`:

```elixir
{:ok, %{"values" => values}} =
  SproutsData.Search.filter_values(client, "industry", %{search: "fin"})

{:ok, _} = SproutsData.Search.filter_values(client, "country", %{search: "germ"})
{:ok, _} = SproutsData.Search.filter_values(client, "industry", %{level: "children", parent: "Financial Services"})
```

Values are plain strings (`["Finance"]`, `["germany"]`) and come 20 to a page (`page: 2`, ...). For places, use the names `"country"`,
`"state"`, `"city"` and `"region"`; each value goes in `geo.places[].value` with the
matching `level`. Document categories have their own filters:

```elixir
SproutsData.Search.document_filter_values(client, "patent", "offices")
```

Fields a category can be sorted by: `SproutsData.Search.sorts(client, "company")`.

## Reading the answer

```elixir
%{
  "results" => [...],            # rows
  "total" => 412,                # matching rows
  "total_is_estimate" => false,  # true means total is a floor
  "total_exact" => 412,          # company/person only
  "has_more" => true,
  "next_cursor" => "...",
  "resolved_search" => %{...},   # see above
  "suggestion" => nil,           # e.g. %{"kind" => "relax", "without" => [...]} when results are thin
  "degradation" => [],           # partial-answer warnings, e.g. "pagination_truncated"
  "meta" => %{"charged_usd" => "0.0187", "balance_usd" => "10.56", "request_id" => "..."}
}
```

Every row has `id`, `category`, `score`, `match_score` (0-1), `matched_filters`, `unmet`
(filters the row only partly meets, with a state such as `"close"` or `"no_data"`) and
`lookup_ref`.

**Company rows** carry fields such as `account_name`, `domain`, `industry`,
`employee_count`, `revenue`, `funding_stage`, `country`, `linkedin_url` and `technology`.

**Person rows** carry fields such as `contact_name`, `title`, `seniority`, `department`,
`country`, `linkedin_url`, `position_start_date` and `prior_company` (past employers),
plus the employer's company fields (`account_name`, `domain`, ...).

Ask for fewer columns with `fields: ["contact_name", "title"]`. Choosing fields doesn't
change the price.

### Getting the full record

A row's `id` is **not always a lookup id**: people are looked up by LinkedIn URL. Every
row's `lookup_ref` says how to fetch it, and `SproutsData.Entities.follow/3` follows it:

```elixir
row = hd(page["results"])
row["lookup_ref"]
#=> %{"by" => "li_url", "id" => "linkedin.com/in/…", "route" => "/v1/entities/people"}

{:ok, record} = SproutsData.Entities.follow(client, row)
```

Lookups cost $0.01 per value found, and are free for records your workspace unlocked in
the last 90 days. See [Companies and people](companies-and-people.md).

## Paging

Search pages by cursor in the body: resend the identical body with `cursor` set to
`next_cursor`. `stream/3` does this for you:

```elixir
client
|> SproutsData.Search.stream(%{category: "company", query: "dental practice software", limit: 100})
|> Stream.map(& &1["domain"])
|> Enum.take(300)
```

- Each page is a separately billed request with its own idempotency key.
- Cursors expire after 24 hours. An expired cursor fails with `422 pagination.cursor_expired`.
- Paging stops at a depth of 10,000 rows (`pagination.depth_exceeded`).
- `limit` is 1-100 rows a page. Bigger pages cost less per row: the first 10 rows carry
  the base price.

To page by hand, pass `cursor:` yourself:

```elixir
{:ok, p1} = SproutsData.Search.search(client, params)
{:ok, p2} = SproutsData.Search.search(client, Map.put(params, :cursor, p1["next_cursor"]))
```

## Similar companies

`SproutsData.Similar.similar/3` finds companies like 1-10 anchors:

```elixir
SproutsData.Similar.similar(client, %{
  anchors: [%{value: "acme.com"}, %{value: "globex.com", weight: 0.5}],
  combine: "or",          # "and": like all anchors together; "or": like any one
  filters: %{geo: %{places: [%{value: "germany", level: "country"}]}},
  limit: 20
})
```

It takes the same company filters as search, and pages the same way
(`SproutsData.Similar.stream/3`). It costs $0.02 up to 10 rows, then $0.01 per 10 rows.

## What the index covers

`SproutsData.Search.coverage/1` (free) reports what each corpus holds and how fresh it is.
Useful for showing users where the data's limits are.

## Repeat-safe billing

Billed searches carry an automatic `Idempotency-Key`. The same key, request and credential
on the same UTC day is charged once, so the SDK's retries are free. To make your own
retries free across processes, pass a stable key:

```elixir
SproutsData.Search.search(client, params, idempotency_key: "nightly-sync:2026-12-18:page-1")
```

Reusing a key with a *different* request that day fails with `409 idempotency.conflict`.
