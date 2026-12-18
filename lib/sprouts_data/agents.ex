defmodule SproutsData.Agents do
  @moduledoc """
  Agent runs: SproutsData's own research agent, which builds a list of companies or people
  from a brief. Runs are asynchronous. Start one, follow its progress, then read the rows.

  **Guide:** [Agent runs](agent-runs.md).

      {:ok, %{"run_id" => id}} =
        SproutsData.Agents.start_run(client, %{
          query: "B2B payments companies in Germany with more than 200 employees",
          effort: "standard",
          criteria: ["Offers a public developer API"]
        })

      {:ok, %{"status" => "completed"}} = SproutsData.Agents.await_run(client, id, timeout: :timer.minutes(15))
      rows = client |> SproutsData.Agents.stream_results(id, %{limit: 100}) |> Enum.to_list()

  ## Lifecycle

  `pending` → `running` → `completed` | `failed` | `cancelled`. Treat unknown statuses as
  `pending`. While running, `progress` reports `stage` (`planning`, `validating`,
  `filling`, `finishing`, `done`), `percent`, `eta_seconds` and `rows`.

  ## Price and safety

  Charged per run by effort tier (`SproutsData.Credits.quote/3` with
  `operation: "agent_run"`). Reading results is included.

  > #### Starting a run isn't idempotent {: .warning}
  >
  > Every `start_run/3` call starts a new, separately charged run. The SDK retries a
  > start only after `429` or `503`, when nothing was started. After a `500` or a timeout,
  > check `list_runs/2` before trying again.

  Scopes: `dsp.agents.write` to start or cancel, `dsp.agents.read` to read.
  """

  import SproutsData.Resource
  alias SproutsData.{Error, HTTP, SSE}

  @terminal ~w(completed failed cancelled)

  @doc "The statuses a run ends in: `[\"completed\", \"failed\", \"cancelled\"]`."
  @spec terminal_statuses() :: [String.t()]
  def terminal_statuses, do: @terminal

  @doc """
  Starts a run (`POST /v1/agents/runs`) and answers `%{"run_id" => ..., "status" => "pending"}`.

  ## Params

    * `:query`: the brief, 1-4000 chars. Required.
    * `:category`: `"company"` (default) or `"person"`. A hint.
    * `:effort`: `"quick"`, `"basic"`, `"standard"` (default), `"detailed"`, `"maximum"` or
      `"auto"`. Sets depth and price. Legacy names (`low`, `medium`, `high`, ...) are accepted.
    * `:criteria`: up to 10 conditions every row must meet.
    * `:enrichments`: up to 20 extra columns to fill.
    * `:exclusion`: up to 1,000 ids to leave out.

  ## Example

      {:ok, %{"run_id" => run_id}} =
        SproutsData.Agents.start_run(client, %{
          query: "Nordic logistics software vendors that sell to retailers",
          effort: "quick",
          enrichments: ["Head of sales"]
        })

  Not retried after a `500` or timeout. See the module doc.
  """
  @spec start_run(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def start_run(client, params, opts \\ []) do
    post(client, "/v1/agents/runs", params, opts)
  end

  @doc """
  Starts a run and returns its event stream in the same call (`Accept: text/event-stream`).

  Takes the same params as `start_run/3`. The first event is `run.created`, whose `data`
  holds the `run_id`. The rest are as in `events/3`. The run starts when the stream is
  first consumed.

      [%{event: "run.created", data: %{"run_id" => run_id}} | _] =
        client
        |> SproutsData.Agents.start_run_stream(%{query: "...", effort: "quick"})
        |> Enum.take(1)
  """
  @spec start_run_stream(SproutsData.Client.t(), SproutsData.params(), keyword()) ::
          Enumerable.t()
  def start_run_stream(client, params, opts \\ []) do
    sse_stream(client, :post, "/v1/agents/runs", Keyword.put(opts, :json, normalize(params)))
  end

  @doc """
  Lists the workspace's runs, newest first (`GET /v1/agents/runs`). Query: `cursor`, `limit` (1-100).

  Each item has `run_id`, `status`, `query`, `effort`, `created_at`, `finished_at` and
  `stop_reason`. Some workspaces answer `501 not_implemented`, so keep your own `run_id`s.
  """
  @spec list_runs(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def list_runs(client, params \\ %{}, opts \\ []),
    do: get(client, "/v1/agents/runs", params, opts)

  @doc "Streams every run in the workspace, newest first. See `list_runs/3`."
  @spec stream_runs(SproutsData.Client.t(), SproutsData.params(), keyword()) :: Enumerable.t()
  def stream_runs(client, params \\ %{}, opts \\ []),
    do: query_stream(client, "/v1/agents/runs", params, opts)

  @doc """
  Gets a run's status, progress and outcome (`GET /v1/agents/runs/{run_id}`).

  The answer includes `status`, `progress`, `stop_reason` (e.g. `"answer_satisfied"`),
  `effort_ran`, `charged_usd`, `coverage`, `insights` and `error`.
  """
  @spec get_run(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def get_run(client, run_id, opts \\ []),
    do: get(client, "/v1/agents/runs/#{seg(run_id)}", %{}, opts)

  @doc """
  Reads one page of a run's rows (`GET /v1/agents/runs/{run_id}/results`).
  Query: `cursor`, `limit` (1-100, default 25).

  The page has `results`, `columns`, `total`, `has_more`, `next_cursor` and `partial`.

  **While the run is still going**, `partial` is `true` and `next_cursor` is always set.
  Reading with it returns only the rows found since the last read, and `has_more: false`
  means "nothing new yet", not "finished". Once the run is `completed`, read from the start.

  Results expire after the retention window (`410 agents.results_expired`).
  """
  @spec results(SproutsData.Client.t(), String.t(), SproutsData.params(), keyword()) ::
          SproutsData.result()
  def results(client, run_id, params \\ %{}, opts \\ []),
    do: get(client, "/v1/agents/runs/#{seg(run_id)}/results", params, opts)

  @doc """
  Streams every row of a run's answer. Use it on finished runs (see `await_run/3`). On a
  running run it stops at the rows found so far.

      rows = client |> SproutsData.Agents.stream_results(run_id, %{limit: 100}) |> Enum.to_list()
  """
  @spec stream_results(SproutsData.Client.t(), String.t(), SproutsData.params(), keyword()) ::
          Enumerable.t()
  def stream_results(client, run_id, params \\ %{}, opts \\ []),
    do: query_stream(client, "/v1/agents/runs/#{seg(run_id)}/results", params, opts)

  @doc "Cancels a run (`POST /v1/agents/runs/{run_id}/cancel`) and answers with the run."
  @spec cancel_run(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def cancel_run(client, run_id, opts \\ []),
    do: post(client, "/v1/agents/runs/#{seg(run_id)}/cancel", %{}, opts, idempotent: true)

  @doc """
  Polls `get_run/3` until the run finishes, and answers with the finished run.

  ## Options

    * `:timeout`: ms to wait in total (default 10 minutes)
    * `:interval`: ms between polls (default 3000)
    * `:on_progress`: a 1-arity function called with each polled run
    * plus the usual request options, applied to each poll

  Returns `{:ok, run}` for **any** finished status, so check `run["status"]`. If the
  timeout passes first, it returns `{:error, %SproutsData.Error{code: "sdk.timeout"}}`,
  with the last polled run in `error.body`. The run carries on on the server.

      {:ok, run} =
        SproutsData.Agents.await_run(client, run_id,
          timeout: :timer.minutes(20),
          on_progress: &IO.inspect(&1["progress"])
        )
  """
  @spec await_run(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def await_run(client, run_id, opts \\ []) do
    SproutsData.Poll.until(
      fn -> get_run(client, run_id, Keyword.drop(opts, [:timeout, :interval, :on_progress])) end,
      &(&1["status"] in @terminal),
      opts
    )
  end

  @doc """
  Streams a run's progress as server-sent events (`GET /v1/agents/runs/{run_id}/events`).

  Returns a lazy stream of `SproutsData.SSE.Event`s. A typical run sends `run.started`,
  several `progress` events (with the `progress` map as `data`), then `run.done`. The
  stream **ends by itself** after `run.done` or `error`. Heartbeats are dropped.

  ## Options

    * `:last_event_id`: resume after this event `id` following a dropped connection
    * plus the usual request options

  ## Example

      client
      |> SproutsData.Agents.events(run_id)
      |> Enum.each(fn
        %{event: "progress", data: %{"stage" => stage, "percent" => pct}} -> IO.puts("\#{stage} \#{pct}%")
        %{event: "run.done"} -> IO.puts("done")
        _ -> :ok
      end)

  The stream blocks the process that consumes it, and has no idle timeout of its own.
  Consume it in a `Task` if the caller has other work. Raises `SproutsData.Error` if the
  stream can't be opened (e.g. `404` for an unknown run).
  """
  @spec events(SproutsData.Client.t(), String.t(), keyword()) :: Enumerable.t()
  def events(client, run_id, opts \\ []) do
    {last_id, opts} = Keyword.pop(opts, :last_event_id)
    headers = if last_id, do: [{"last-event-id", to_string(last_id)}], else: []

    sse_stream(
      client,
      :get,
      "/v1/agents/runs/#{seg(run_id)}/events",
      Keyword.update(opts, :headers, headers, &(&1 ++ headers))
    )
  end

  @stream_end ["run.done", "error"]

  defp sse_stream(client, method, path, opts) do
    # Open lazily: nothing is sent until the stream is enumerated.
    [nil]
    |> Stream.flat_map(fn nil -> open_sse(client, method, path, opts) end)
    |> Stream.transform("", fn chunk, buffer -> SSE.parse(buffer <> chunk) end)
    # Emit a marker right after a closing event so the stream halts without waiting for
    # another chunk (the server may keep the connection open with heartbeats).
    |> Stream.flat_map(fn
      %SSE.Event{event: name} = event when name in @stream_end -> [event, :stop]
      event -> [event]
    end)
    |> Stream.take_while(&(&1 != :stop))
  end

  defp open_sse(client, method, path, opts) do
    req =
      client
      |> HTTP.build(method, path, Keyword.merge(opts, accept: "text/event-stream", into: :self))
      |> Req.merge(receive_timeout: :infinity)

    case Req.request(req) do
      {:ok, %Req.Response{status: status} = resp} when status in 200..299 ->
        chunks(resp.body)

      {:ok, %Req.Response{} = resp} ->
        body = resp.body |> chunks() |> Enum.to_list() |> IO.iodata_to_binary()
        raise Error.from_response(resp.status, resp.headers, decode(body))

      {:error, exception} ->
        raise Error.transport(exception)
    end
  end

  # Req.Response.Async is enumerable (and cancels itself on halt); buffered bodies are not.
  defp chunks(body) when is_binary(body), do: [body]
  defp chunks(body), do: body

  defp decode(body) do
    case Jason.decode(body) do
      {:ok, decoded} -> decoded
      _ -> body
    end
  end
end
