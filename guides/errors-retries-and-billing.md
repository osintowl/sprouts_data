# Errors, retries and billing

This guide covers what can go wrong, what the SDK does about it on its own, and how to
keep spending predictable.

## Errors

Every failure is `{:error, %SproutsData.Error{}}`. API errors are
[RFC 9457](https://www.rfc-editor.org/rfc/rfc9457) problem details:

```elixir
%SproutsData.Error{
  status: 402,
  code: "credits.insufficient",           # branch on this
  title: "Insufficient credits",
  detail: "…",                            # for humans; never branch on it
  request_id: "fd5b4c19…",                # quote this to support
  extra: %{"available_usd" => "0.10", "required_usd" => "1.00"},
  errors: nil,                            # field errors on 422
  next_step: …,                           # the API's hint, when it gives one
  retry_after_ms: nil
}
```

`SproutsData.Error` is an exception, so `raise error` works and gives a readable message:
`HTTP 402 credits.insufficient: … (request_id: …)`.

### Codes you'll meet

| Status | `code` | What to do |
| --- | --- | --- |
| 401 | `auth.unauthorized` | Bad or revoked key. A revoked key is refused within seconds |
| 403 | `auth.insufficient_scope` | Give the key the scope (see [Getting started](getting-started.md#scopes)) |
| 403 | `auth.browser_key` | The request had an `Origin` header. Call from a server only |
| 402 | `credits.insufficient` | Top up in the dashboard. `extra` has `available_usd` and `required_usd` |
| 402 | `credits.wallet_frozen` | The workspace balance is frozen. Contact SproutsData |
| 404 | various (`export.not_found`, ...) | Unknown id, or not ready yet |
| 409 | `idempotency.conflict` | The same `Idempotency-Key` was used for a different request today |
| 409 | `tools.run_finished`, `lists.*`, ... | The resource's state doesn't allow it |
| 410 | `agents.results_expired`, `enrichment.results_expired` | Past retention. Save results sooner |
| 422 | `request.invalid` | See `error.errors`. An unknown path or method is also `request.invalid` |
| 422 | `pagination.cursor_expired`, `cursor_invalid`, `depth_exceeded` | Start paging again (cursors last 24 h, depth 10,000) |
| 422 | `relationship.anchor_not_found` | A company in the question couldn't be resolved |
| 429 | `quota.burst_exceeded`, `quota.concurrency_exceeded` | Retried automatically. Slow down if it persists |
| 503 | `service.unavailable`, `service.overloaded`, `upstream.unavailable`, `credits.unavailable`, `auth.unavailable` | Retried automatically |
| 504 | `upstream.timeout` | Retried only when safe (see below) |

The `422 request.invalid` errors never echo the values you sent, only where they were wrong:

```elixir
{:error, %SproutsData.Error{code: "request.invalid", errors: errors}} = SproutsData.Search.search(client, bad)
errors
#=> [%{"loc" => ["body", "person", "filters", "employment_history", "groups"],
#      "msg" => "Field required", "type" => "missing"}]
```

### Errors from the SDK itself

| `code` | When |
| --- | --- |
| `"sdk.transport"` | No HTTP answer (DNS, TLS, connection reset). `error.reason` holds the cause |
| `"sdk.timeout"` | An `await_*` helper gave up waiting. `error.body` holds the last state |
| `"sdk.decode"` | The answer claimed to be JSON but wasn't |

`ArgumentError` is raised (not returned) for programming mistakes: no API key, an unknown
entity kind, a tool id that isn't `"area/name"`.

## Retries

The SDK retries on its own, and **never in a way that could charge you twice or start
something twice**:

| Failure | Retried? |
| --- | --- |
| `429`, `503` | **Always.** The API guarantees nothing ran |
| `500`, `502`, `504`, network errors | **Only when safe:** `GET`/`PUT`/`DELETE`, cancels, renames, quotes, and any call carrying an `Idempotency-Key` |
| Anything else | Never |

- The wait is the answer's `Retry-After` (or `extra.retry_after`). Without one, it's
  exponential back-off with jitter from `retry_base_delay_ms` (500 ms).
- If the server asks for a wait longer than `max_retry_delay_ms` (30 s), the SDK returns
  the error instead of sleeping, so you can schedule the retry yourself.
- `max_retries` defaults to 2. Change it per client or per call (`max_retries: 0`).

```elixir
client = SproutsData.new(max_retries: 5, max_retry_delay_ms: 60_000)
SproutsData.Agents.start_run(client, params, max_retries: 0)
```

## Idempotency

An `Idempotency-Key` makes a call safe to repeat:

| Route | Key | Effect of a repeat with the same key |
| --- | --- | --- |
| Billed reads: search, similar, entities, relationships, org chart | added automatically | Same request, same day (UTC): charged once, answers `charged_usd: "0"` |
| `Enrichment.lookup`, `Tools.run`, `Feedback.report` | added automatically | Returns the first answer |
| `Enrichment.create_job` | **required**, added automatically if you don't pass one | Returns the first job |
| `Agents.start_run` | ignored by the API | Every call is a new run |

The automatic key is per call, so it protects the SDK's own retries. To make *your*
retries free too (a job re-run after a crash, a queue redelivery), pass a stable key:

```elixir
SproutsData.Search.search(client, params, idempotency_key: "sync:#{account_id}:#{Date.utc_today()}")
```

Keys are 1-120 characters from `A-Z a-z 0-9 . _ : -`. Turn automatic keys off with
`SproutsData.new(auto_idempotency: false)`.

## Rate limits

- 60 requests a minute per workspace per endpoint, over a sliding 60-second window.
- 600 a minute for polling routes (reading agent runs, endpoint runs, enrichment jobs and results).
- Limited answers carry `X-RateLimit-*` and `RateLimit-*` headers (use `raw: true` to see them).

Over the limit, you get `429 quota.burst_exceeded`, which the SDK retries after
`Retry-After`. For bulk work, keep concurrency modest. For example:

```elixir
domains
|> Task.async_stream(&SproutsData.Entities.companies(client, [&1]), max_concurrency: 4, timeout: 60_000)
|> Enum.to_list()
```

Better still, batch: lookups take up to 50 values per call (1,000 by id).

## Billing

Money is US dollars, as exact decimal strings. Every answer reports its cost:

```elixir
SproutsData.charged_usd(page)   #=> "0.005"
SproutsData.balance_usd(page)   #=> "10.995"
```

A few answers (org charts, for example) don't carry `meta.charged_usd`. The usage history
always does:

```elixir
client
|> SproutsData.Usage.stream_history(%{limit: 100})
|> Enum.take(20)
|> Enum.map(&{&1["occurred_at"], &1["action_type"], &1["charged_usd"]})
```

### Default prices

These are defaults and can change. `SproutsData.Credits.quote/3` gives the live price:

| Operation | Price |
| --- | --- |
| Search, `fast` | $0.005 up to 10 rows, then $0.0008 a row |
| Search, `auto` | $0.00595 up to 10 rows, then $0.00085 a row |
| Similar, relationship pages | $0.02 up to 10 rows, then $0.01 per 10 rows |
| Shared institutions | $0.02 flat |
| Entity lookup | $0.01 per value found (free if unlocked in the last 90 days) |
| Org chart | $0.01 per call that found something |
| Agent run | by effort tier |
| Enrichment | per value found (email $0.01, phone $0.09) |
| Endpoints | per the endpoint's `price` |
| Anything that finds nothing | free |

```elixir
SproutsData.Credits.quote(client, %{operation: "search", rows: 100})
SproutsData.Credits.quote(client, %{operation: "agent_run", effort: "detailed"})
SproutsData.Credits.quote(client, %{operation: "enrichment", fields: ["EMAIL"], rows: 5_000})
```

### Keeping spend under control

- **Bound every stream** with `Enum.take/2`.
- **Use bigger pages** (`limit: 100`): the base price covers the first 10 rows.
- **Check the balance** before big batches (`SproutsData.Credits.get/1`), and handle
  `402 credits.insufficient`.
- **Give autonomous agents the read-only toolset** (`SproutsData.Jido.read_only_actions/0`)
  and a key scoped to what they need.
- **Watch the usage metrics:** `SproutsData.Usage.metrics(client, %{from: ..., to: ...})`.
- Funds can be added only in the dashboard (`/billing`, $10-$1,000 per top-up). The API
  can't add funds.
