# Endpoints (Tools API)

The Endpoints API (`/tools/v1`) is a catalog of thousands of ready-made data endpoints:
ad libraries, marketplaces, company websites, public registries and more. Each one has an
id in `area/name` form (`"meta-ad-library/ad"`), an input JSON Schema and a price. You find
one, quote it, and run it. `SproutsData.Tools` wraps all of it.

## Find an endpoint

The catalog is free to browse:

```elixir
{:ok, %{"items" => categories}} = SproutsData.Tools.categories(client)
# each: %{"name" => ..., "slug" => ..., "tool_count" => ...}

{:ok, %{"items" => groups}} = SproutsData.Tools.groups(client, %{category: "advertising"})
{:ok, group} = SproutsData.Tools.group(client, "meta-ad-library")   # with its "tools"

{:ok, %{"items" => tools, "total" => total}} =
  SproutsData.Tools.list(client, %{q: "ads a company is running", limit: 20})
```

`list/3` ranks by relevance to `q` and returns up to 500 at a time. Filter with
`category` and `group`.

## Read its contract

```elixir
{:ok, tool} = SproutsData.Tools.get(client, "anthropic/list-posts")

tool["input_schema"]     # JSON Schema the input must match
tool["output_schema"]    # may be nil
tool["example_output"]
tool["price"]            # %{"basis" => "per_call" | "per_10_records", "usd" => "0.03", "max_usd" => "0.03", ...}
tool["latency"]          # %{"typical_seconds" => ..., "max_seconds" => ...}
tool["mode"]             # "sync" | "async"
tool["personal_data"]    # true if it returns personal data
tool["available"]        # false while paused or retired
```

## Quote, then run

```elixir
# "anthropic/list-posts": newest posts in one section of anthropic.com
# input_schema properties: category, q, limit, offset
input = %{"category" => "engineering", "limit" => 1}

{:ok, quote} = SproutsData.Tools.quote(client, "anthropic/list-posts", input)
quote["runnable"]; quote["max_usd"]; quote["not_runnable_reason"]

{:ok, run} = SproutsData.Tools.run(client, "anthropic/list-posts", input, wait_seconds: 20)
```

`run/4` waits up to `wait_seconds` (the server caps it at 20) for the run to finish.
Quick endpoints usually come back finished:

```elixir
%{
  "run_id" => "…",
  "status" => "succeeded",
  "output" => %{...},
  "cost" => %{"charged_usd" => "0.03", "price_usd" => "0.03"},
  "billable_units" => 1,
  "latency_ms" => 990
}
```

That's the shape of a real run of this endpoint, which finished in about a second for
$0.03.

Slower ones come back `"queued"` or `"running"`. Wait for those with `await_run/3`:

```elixir
{:ok, run} = SproutsData.Tools.await_run(client, run["run_id"], timeout: :timer.minutes(2))
```

| Status | Meaning |
| --- | --- |
| `queued`, `running` | In progress. `queue_position` and `queue_reason` (`capacity`/`paused`) explain waits |
| `succeeded` | `output` is set |
| `no_match` | Ran, but found nothing for this input |
| `rejected` | The input was refused |
| `failed`, `unresolved`, `expired` | Didn't produce an answer |
| `cancelled` | You cancelled it |

`output` is set only on `succeeded`. Runs carry an automatic idempotency key, so a retried
start returns the first run rather than starting another.

## Inspect and manage runs

```elixir
SproutsData.Tools.get_run(client, run_id)
SproutsData.Tools.run_events(client, run_id)     # stored timeline: queued, starting, running, finished, ...
SproutsData.Tools.cancel_run(client, run_id)     # 409 tools.run_finished once it has ended
SproutsData.Tools.delete_run(client, run_id)
client |> SproutsData.Tools.stream_runs(%{tool: "anthropic/list-posts"}) |> Enum.take(20)
```

Run reads and events are free. **Only the credential that started a run can see it**, so
other API keys in the same workspace won't find it.

## Request size

Inputs are capped at 64 KiB. A larger body fails with `413 request.too_large`.
