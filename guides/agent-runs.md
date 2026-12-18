# Agent runs

An **agent run** is SproutsData's own research agent. You give it a brief, and it plans
searches, checks candidates against your criteria, fills in extra columns, and builds a
list. Runs take from seconds to minutes, so they're asynchronous: start one, follow its
progress, then read the rows.

Use a run when a single search can't answer the question: multi-step criteria ("has a
public API and raised in the last year"), judgement calls, or enrichment columns. For
anything a filter can express, a search is faster and cheaper.

## Start a run

```elixir
{:ok, %{"run_id" => run_id, "status" => "pending"}} =
  SproutsData.Agents.start_run(client, %{
    query: "B2B payments companies in Germany with more than 200 employees",
    category: "company",                     # or "person"; a hint
    effort: "standard",
    criteria: ["Offers a public developer API", "Raised funding since 2024"],
    enrichments: ["Head of engineering", "Primary payment rails supported"],
    exclusion: ["acme.com"]                # ids to leave out (≤1,000)
  })
```

| Field | Notes |
| --- | --- |
| `query` | The brief, up to 4,000 characters. Required |
| `effort` | `"quick"`, `"basic"`, `"standard"` *(default)*, `"detailed"`, `"maximum"` or `"auto"`. Sets depth and price |
| `criteria` | Up to 10 conditions every row must meet |
| `enrichments` | Up to 20 extra columns to fill |
| `exclusion` | Up to 1,000 ids to leave out (e.g. accounts you already have) |

**Price:** by effort tier. Check it first, free:

```elixir
{:ok, quote} = SproutsData.Credits.quote(client, %{operation: "agent_run", effort: "quick"})
quote["usd"]   #=> "0.0102" (at the time of writing)
```

> #### Starting a run is never retried after a 500 or timeout {: .warning}
>
> `POST /v1/agents/runs` has no idempotency: every call starts a new, separately charged
> run. So the SDK retries a start only after `429` or `503`, when the API guarantees
> nothing was started. After a `500` or a timeout, check `list_runs/2` before trying
> again.

## Wait for it

The simplest way is to poll:

```elixir
{:ok, run} =
  SproutsData.Agents.await_run(client, run_id,
    timeout: :timer.minutes(15),
    interval: 5_000,
    on_progress: fn run -> IO.inspect(run["progress"], label: run["status"]) end
  )

run["status"]       #=> "completed" | "failed" | "cancelled"
run["stop_reason"]  #=> e.g. "answer_satisfied"
```

`await_run/3` returns `{:ok, run}` for **any** finished status, so check `run["status"]`.
If the timeout passes first, it returns `{:error, %SproutsData.Error{code: "sdk.timeout"}}`
with the last run in `error.body`, and the run keeps going on the server.

Statuses go `pending` → `running` → `completed` | `failed` | `cancelled`. Treat any status
you don't recognise as still pending.

`progress` looks like `%{"stage" => "filling", "percent" => 60, "eta_seconds" => 40, "rows" => 12}`.
Stages are `planning`, `validating`, `filling`, `finishing`, then `done`. `percent` and
`eta_seconds` may be `nil`.

## Follow it live (server-sent events)

`events/3` gives a lazy stream of `SproutsData.SSE.Event`s:

```elixir
client
|> SproutsData.Agents.events(run_id)
|> Enum.each(fn
  %{event: "progress", data: %{"stage" => stage, "percent" => pct}} -> IO.puts("#{stage} #{pct}%")
  %{event: "run.done", data: data} -> IO.puts("done: #{data["status"]}")
  %{event: "error", data: data} -> IO.puts("failed: #{inspect(data)}")
  _other -> :ok
end)
```

A typical stream is `run.started`, several `progress` events, then `run.done`. The stream
**ends by itself** after `run.done` or `error`. Heartbeats are dropped. Each event's `id`
is the run's own sequence number. To resume after a dropped connection, pass the last
one you saw:

```elixir
SproutsData.Agents.events(client, run_id, last_event_id: "17")
```

The stream raises `SproutsData.Error` if it can't be opened (for example
`404` for an unknown run).

> #### Streams block the calling process {: .info}
>
> Read the event stream in a `Task` (or a GenServer) if the caller has other work. Req
> delivers the chunks to the process that opened the stream, so consume it there.

### Start and stream in one call

```elixir
[%{event: "run.created", data: %{"run_id" => run_id}} | _] =
  client
  |> SproutsData.Agents.start_run_stream(%{query: "...", effort: "quick"})
  |> Enum.take(1)
```

This sends `Accept: text/event-stream`, so the start answers with the event stream
directly, beginning with `run.created`.

## Read the rows

```elixir
{:ok, page} = SproutsData.Agents.results(client, run_id, %{limit: 100})
page["results"]; page["columns"]

rows = client |> SproutsData.Agents.stream_results(run_id, %{limit: 100}) |> Enum.to_list()
```

Reading results doesn't add a charge: the run's price covers them.

You can read **while a run is going**. The page then has `partial: true` and `next_cursor`
is always set. Reading again with that cursor returns only the rows found since. Note that
`has_more: false` there means "no more rows yet", not "finished". Once the run completes,
read from the start for the final answer. Results expire after the retention window
(`410 agents.results_expired`), so save what you need.

## Cancel, list

```elixir
SproutsData.Agents.cancel_run(client, run_id)

client |> SproutsData.Agents.stream_runs() |> Enum.take(10)   # newest first
```

`list_runs/2` may answer `501 not_implemented` on some workspaces, so **store your own
`run_id`s**.

## Rate limits

Run reads are polling routes, allowed 600 requests a minute. Too many runs at once fail
with `429 quota.concurrency_exceeded`. The SDK retries that, but if it persists, wait for
some runs to finish.
