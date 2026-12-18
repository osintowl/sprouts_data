# Getting started

This guide takes you from nothing to a working search in about five minutes, and explains
the conventions every other part of the SDK follows.

> #### Every key is live {: .warning}
>
> SproutsData has no test or sandbox keys. Every API key spends real money from your
> workspace balance. Prices are small (most calls cost a fraction of a cent to a few
> cents), but loops and unbounded streams add up. Use `SproutsData.Credits.quote/3` to
> price something before you run it.

## 1. Install

Add the package to `mix.exs`:

```elixir
def deps do
  [
    {:sprouts_data, github: "osintowl/sprouts_data"}
    # once published to Hex:
    # {:sprouts_data, "~> 0.1"}
  ]
end
```

To use the [Jido](https://hex.pm/packages/jido) integration (actions, a plugin, an
example agent and LLM tools), add Jido too. Without it, the `SproutsData.Jido.*` modules
are simply not compiled:

```elixir
{:jido, "~> 2.4"}
```

## 2. Get an API key

Create a key in the SproutsData dashboard under **API keys**
(`https://dashboard.sproutsdata.ai/api-keys`). Keys start with `sk_dsp_live_`, and the API
can't create them. Give the key only the [scopes](#scopes) it needs.

Keys are server-side only: the API refuses any request with an `Origin` header (that is,
any browser request) with `403 auth.browser_key`.

## 3. Configure the client

The client looks for the key in this order:

1. the `:api_key` option to `SproutsData.new/1`
2. application config: `config :sprouts_data, api_key: ...`
3. the `SPROUTS_API_KEY` environment variable

The usual setup is runtime config:

```elixir
# config/runtime.exs
config :sprouts_data, api_key: System.fetch_env!("SPROUTS_API_KEY")
```

Then:

```elixir
client = SproutsData.new()
```

A client is a plain struct. It holds no connection or process, so build it once and pass
it around, or build it per request; both are cheap. Inspecting it masks the key:

```elixir
iex> SproutsData.new()
#SproutsData.Client<%{api_key: "sk_dsp_live_…", base_url: "https://api.sproutsdata.ai"}>
```

Every config key also works as an option to `new/1`, for example
`SproutsData.new(max_retries: 4, receive_timeout: 60_000)`. See `SproutsData.Client` for
the full list.

## 4. Make your first call

Check the balance (free):

```elixir
{:ok, credits} = SproutsData.Credits.get(client)
credits["balance_usd"]
#=> "11.00"
```

Then run a search (about half a cent):

```elixir
{:ok, page} =
  SproutsData.Search.search(client, %{
    category: "company",
    query: "payments companies in Germany",
    limit: 5
  })

page["total"]                          # matching rows (an estimate if page["total_is_estimate"])
Enum.map(page["results"], & &1["account_name"])
SproutsData.charged_usd(page)          #=> "0.005"
SproutsData.balance_usd(page)          #=> "10.995"
```

## Conventions

These hold across the whole SDK.

### Calls return `{:ok, body}` or `{:error, error}`

`body` is the decoded JSON answer, **with string keys**, exactly as the API sent it. The
SDK doesn't wrap answers in structs: SproutsData adds fields often, and a map keeps every
one of them.

Errors are always `%SproutsData.Error{}`. Branch on `error.code`:

```elixir
case SproutsData.Search.search(client, params) do
  {:ok, page} -> page["results"]
  {:error, %SproutsData.Error{code: "credits.insufficient", extra: extra}} ->
    {:top_up_needed, extra["required_usd"]}
  {:error, %SproutsData.Error{code: "quota.burst_exceeded"}} -> :slow_down
  {:error, error} -> raise error
end
```

See [Errors, retries and billing](errors-retries-and-billing.md).

### Params are maps or keyword lists, with atom or string keys

These are equivalent:

```elixir
SproutsData.Search.search(client, %{category: "company", query: "fintech"})
SproutsData.Search.search(client, category: "company", query: "fintech")
SproutsData.Search.search(client, %{"category" => "company", "query" => "fintech"})
```

Field names are the API's own (`connection_basis`, `include_domains`, ...), so the
[API reference](https://dashboard.sproutsdata.ai/docs/api-reference/introduction) applies
directly. The SDK doesn't rename anything.

### The last argument is always request options

Every function takes `opts` as its last argument:

| Option | Effect |
| --- | --- |
| `idempotency_key: "..."` | Sent as `Idempotency-Key` (overrides the automatic one) |
| `request_id: "..."` | Sent as `X-Request-Id`, echoed back in the answer |
| `timeout_ms: 5_000` | Sent as `X-Request-Timeout-Ms`, shortening the server's 25 s budget |
| `max_retries: 0` | Overrides the client's retry count for this call |
| `raw: true` | Returns a `SproutsData.Response` with status and headers instead of the body |
| `headers: [{"x", "y"}]` | Extra headers |

### Paged routes have `stream*` twins

Functions such as `SproutsData.Search.stream/3` return lazy streams that fetch pages
only as you consume them:

```elixir
client
|> SproutsData.Search.stream(%{category: "person", query: "heads of data at fintechs", limit: 100})
|> Enum.take(250)   # 3 pages, then stops
```

> #### Streams are billed per page {: .info}
>
> On billed routes, every page fetched is charged. Bound a stream with `Enum.take/2`
> rather than `Enum.to_list/1`. A failed page raises `SproutsData.Error`, since streams
> can't return error tuples.

### Money is decimal strings

Every amount is an exact US-dollar string (`"0.005"`), never a float. Parse it with
[Decimal](https://hex.pm/packages/decimal) if you need to add amounts up. The `credits_*`
fields the API also sends are deprecated (1 credit = $0.01).

## Scopes

Each operation needs any one of its listed scopes, and a missing scope fails with
`403 auth.insufficient_scope`. The scopes are:

`dsp.search.read`, `dsp.entities.read`, `dsp.lists.read`, `dsp.lists.write`,
`dsp.usage.read`, `dsp.agents.read`, `dsp.agents.write`, `dsp.enrichment.read`,
`dsp.enrichment.write`, `dsp.tools.read`, `dsp.tools.write`.

The names follow the API areas (`dsp.agents.*` for agent runs, `dsp.tools.*` for the
Endpoints API, and so on). The exact scopes for each operation are on its page in the
[API reference](https://dashboard.sproutsdata.ai/docs/agents/authentication/scopes).
A key for an autonomous agent should get only the read scopes it needs.

## Where next

- [Searching](searching.md): categories, filters, paging and reading results
- [Companies and people](companies-and-people.md): lookups, relationships and org charts
- [Agent runs](agent-runs.md): long-running research with live progress
- [Jido and AI agents](jido.md): give an LLM agent SproutsData as tools
- [Cookbook](cookbook.md): complete recipes, such as talent-flow analysis for M&A
