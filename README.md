# SproutsData for Elixir

[![CI](https://github.com/osintowl/sprouts_data/actions/workflows/ci.yml/badge.svg)](https://github.com/osintowl/sprouts_data/actions/workflows/ci.yml)
[![Hex.pm](https://img.shields.io/hexpm/v/sprouts_data.svg)](https://hex.pm/packages/sprouts_data)
[![Docs](https://img.shields.io/badge/hex-docs-blue.svg)](https://hexdocs.pm/sprouts_data)
[![License: BSD-3-Clause](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](LICENSE)

An Elixir client for the [SproutsData API](https://dashboard.sproutsdata.ai/docs/api-reference/introduction): companies, people and
documents search, lookups, relationships, org charts, research agents, enrichment and the
Endpoints catalog. It also includes [Jido](https://hex.pm/packages/jido) actions, so AI
agents can use all of it as tools.

```elixir
client = SproutsData.new()

{:ok, page} =
  SproutsData.Search.search(client, %{
    category: "company",
    query: "payments companies in Germany with 200-5000 employees",
    limit: 10
  })

for row <- page["results"], do: IO.puts("#{row["account_name"]} (#{row["domain"]})")
SproutsData.charged_usd(page)   #=> "0.00595"
```

> **Unofficial.** This is a community SDK. It isn't made, endorsed or supported by
> SproutsData, whose name is used here only to describe what the library connects to.

## Features

- **All 71 documented operations**: search, similar, 9 entity kinds, relationships, org
  charts, agent runs, enrichment, lists, exports, credits, usage, feedback, and the
  Endpoints (Tools) API. Exercised against the live API (see the
  [changelog](CHANGELOG.md) for the exceptions).
- **Retries that can't charge you twice.** `429`/`503` are always retried, and everything
  else only when the call is idempotent. `Retry-After` is honored.
- **Automatic idempotency keys** on billed reads, so the SDK's retries are charged once.
- **Lazy streams** for every paged route: only the pages you consume are fetched (and billed).
- **Live agent-run progress** over server-sent events, with resume.
- **`await_*` helpers** for agent runs, enrichment jobs, exports and endpoint runs.
- **Typed errors** (`SproutsData.Error`, from RFC 9457 problem details). Branch on `code`.
- **Jido integration**: 31 actions, a plugin, an example agent, LLM tool schemas and a
  tool-call runner. It's optional, and compiled only when `:jido` is present.
- **Small dependency footprint:** [Req](https://hex.pm/packages/req) and Jason.

## Installation

```elixir
def deps do
  [
    {:sprouts_data, "~> 0.1"},
    # optional: Jido actions, plugin and agent
    {:jido, "~> 2.4"}
  ]
end
```

Requires Elixir 1.15+ (1.18+ for the Jido integration, as Jido requires it).

## Configuration

Create an API key in the [SproutsData dashboard](https://dashboard.sproutsdata.ai/api-keys), then:

```elixir
# config/runtime.exs
config :sprouts_data, api_key: System.fetch_env!("SPROUTS_API_KEY")
```

Or pass `SproutsData.new(api_key: "sk_dsp_live_…")`, or just export `SPROUTS_API_KEY`.

> **Every SproutsData key is live and spends real money.** There are no test keys. Most
> calls cost a fraction of a cent to a few cents. Price anything with
> `SproutsData.Credits.quote/3` first, and bound streams with `Enum.take/2`.

## A tour

```elixir
client = SproutsData.new()

# Search companies, people or documents, in plain language or with filters
SproutsData.Search.search(client, %{category: "person", query: "heads of data at fintechs in London"})

# Lazy paging: fetches 3 pages of 100, then stops
client |> SproutsData.Search.stream(%{category: "company", query: "dental software", limit: 100}) |> Enum.take(250)

# Full records, and the record behind any search row
SproutsData.Entities.companies(client, ["acme.com", "globex.com"])
SproutsData.Entities.follow(client, search_row)   # uses the row's lookup_ref

# Lookalikes
SproutsData.Similar.similar(client, %{anchors: [%{value: "acme.com"}], limit: 20})

# Who knows whom
SproutsData.Relationships.connections(client, %{companies: [%{value: "acme.com"}, %{value: "globex.com"}]})

# How a company is staffed
SproutsData.OrgChart.get(client, %{domain: "acme.com", metrics: ["new_joiners", "job_openings"]})

# A research agent, with live progress
{:ok, %{"run_id" => id}} = SproutsData.Agents.start_run(client, %{query: "Nordic logistics SaaS selling to retailers", effort: "quick"})
SproutsData.Agents.events(client, id) |> Enum.each(&IO.inspect/1)
SproutsData.Agents.stream_results(client, id) |> Enum.to_list()

# Contact enrichment
SproutsData.Enrichment.lookup(client, %{fields: ["EMAIL"], items: [%{full_name: "Jane Doe", company_domain: "acme.com"}]})

# Thousands of ready-made data endpoints
SproutsData.Tools.list(client, %{q: "ads a company is running"})

# Balance and live prices
SproutsData.Credits.get(client)
SproutsData.Credits.quote(client, %{operation: "agent_run", effort: "standard"})
```

Every call returns `{:ok, body}` (the decoded JSON, string keys) or
`{:error, %SproutsData.Error{}}`:

```elixir
case SproutsData.Search.search(client, params) do
  {:ok, page} -> page["results"]
  {:error, %SproutsData.Error{code: "credits.insufficient"}} -> :top_up
  {:error, error} -> raise error
end
```

## AI agents (Jido)

```elixir
# A single action
{:ok, %{search: page}} =
  Jido.Exec.run(SproutsData.Jido.Actions.Search, %{query: "dental practice software", limit: 5}, %{})

# An agent with every SproutsData action
defmodule MyApp.Prospector do
  use Jido.Agent, name: "prospector", plugins: [SproutsData.Jido.Plugin]
end

# An LLM agent (jido_ai) with the read-only toolset
defmodule MyApp.Researcher do
  use Jido.AI.Agent,
    name: "researcher",
    tools: SproutsData.Jido.read_only_actions(),
    tool_timeout_ms: 60_000,
    tool_max_retries: 0
end

# Or any model API: JSON tool schemas plus a runner for its tool calls
SproutsData.Jido.tool_schemas()
SproutsData.Jido.run_tool("sprouts_search", ~s({"query": "fintech in Berlin"}))
```

See the [Jido guide](guides/jido.md) for client resolution, signals, toolsets and the
timeout settings that keep LLM agents from paying twice.

## Guides

| Guide | |
| --- | --- |
| [Getting started](guides/getting-started.md) | Install, configure, conventions |
| [Searching](guides/searching.md) | Categories, modes, filters, reading results, paging |
| [Companies and people](guides/companies-and-people.md) | Lookups, relationships, org charts |
| [Agent runs](guides/agent-runs.md) | Long-running research, live events, results |
| [Enrichment](guides/enrichment.md) | Emails and phones, lookups and jobs |
| [Lists and exports](guides/lists-and-exports.md) | Saved lists, CSV exports |
| [Endpoints](guides/endpoints.md) | The Tools API catalog and runs |
| [Errors, retries and billing](guides/errors-retries-and-billing.md) | Error codes, retry rules, idempotency, prices |
| [Jido and AI agents](guides/jido.md) | Actions, plugin, agents, LLM tools |
| [Cookbook](guides/cookbook.md) | Talent flow, account lists, competitor maps, spend guard |
| [Testing your code](guides/testing.md) | Stubbing the API with `Req.Test` |

The full documentation, including the API reference for every module, is on
[HexDocs](https://hexdocs.pm/sprouts_data).

## Modules

| Module | API routes |
| --- | --- |
| `SproutsData.Search` | `POST /v1/search`, filter values, sorts, coverage |
| `SproutsData.Similar` | `POST /v1/similar` |
| `SproutsData.Entities` | `POST /v1/entities/*` |
| `SproutsData.Relationships` | `POST /v1/relationships*` |
| `SproutsData.OrgChart` | `/v1/org-chart*` |
| `SproutsData.Agents` | `/v1/agents/runs*` (including SSE) |
| `SproutsData.Enrichment` | `/v1/enrichment/*` |
| `SproutsData.Lists` | `/v1/lists*` |
| `SproutsData.Exports` | `/v1/search/export`, `/v1/lists/{id}/export`, `/v1/exports/*` |
| `SproutsData.Credits` | `/v1/credits*` |
| `SproutsData.Usage` | `/v1/usage/*` |
| `SproutsData.Feedback` | `/v1/feedback*` |
| `SproutsData.Tools` | `/tools/v1/*` |
| `SproutsData.HTTP` | any route, for anything not wrapped yet |

## Development

```sh
mix deps.get
mix test            # stubbed; never calls the live API
mix docs            # builds the docs into doc/
mix format --check-formatted
```

Bug reports and pull requests are welcome. If SproutsData changes its API, please open an
issue with the `request_id` of a failing call.

## License

BSD 3-Clause. See [LICENSE](LICENSE).
