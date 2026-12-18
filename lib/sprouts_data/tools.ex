defmodule SproutsData.Tools do
  @moduledoc """
  The Endpoints API (`/tools/v1`): a catalog of thousands of ready-made data endpoints (ad
  libraries, marketplaces, websites, registries, ...) that you can find, quote and run.

  **Guide:** [Endpoints (Tools API)](endpoints.md).

      {:ok, %{"items" => tools}} = SproutsData.Tools.list(client, %{q: "posts from a company blog"})
      {:ok, tool} = SproutsData.Tools.get(client, "anthropic/list-posts")
      tool["input_schema"]

      {:ok, run} = SproutsData.Tools.run(client, "anthropic/list-posts", %{"category" => "engineering", "limit" => 1})
      {:ok, run} = SproutsData.Tools.await_run(client, run["run_id"])
      run["output"]

  Endpoint ids have the form `"area/name"`. Functions that take one raise `ArgumentError`
  for anything else.

  ## Run statuses

  `queued` and `running`, then one of `succeeded` (`output` is set), `no_match`,
  `rejected`, `failed`, `unresolved`, `cancelled` or `expired`.

  ## Price

  The catalog, quotes, run reads and events are free. A run costs the endpoint's `price`
  (see `get/3` or `quote/4`). Only the credential that started a run can see it.

  Scopes: `dsp.tools.read`, `dsp.tools.write`.
  """

  import SproutsData.Resource

  @terminal ~w(succeeded no_match rejected failed unresolved cancelled expired)

  @doc "The statuses a run ends in."
  @spec terminal_statuses() :: [String.t()]
  def terminal_statuses, do: @terminal

  @doc "Catalog categories (`GET /tools/v1/categories`): `items` of `%{name, slug, tool_count}`."
  @spec categories(SproutsData.Client.t(), keyword()) :: SproutsData.result()
  def categories(client, opts \\ []), do: get(client, "/tools/v1/categories", %{}, opts)

  @doc """
  Endpoint groups (`GET /tools/v1/groups`), usually one per data source.
  Query: `category` (a slug), `q` (matches group names and their endpoints).
  """
  @spec groups(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def groups(client, params \\ %{}, opts \\ []), do: get(client, "/tools/v1/groups", params, opts)

  @doc "One group with its endpoints, prices and runnable count (`GET /tools/v1/groups/{slug}`)."
  @spec group(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def group(client, slug, opts \\ []), do: get(client, "/tools/v1/groups/#{seg(slug)}", %{}, opts)

  @doc """
  Searches the catalog (`GET /tools/v1/tools`). Free.

  Query: `q` (what you need; results are ranked by relevance), `category`, `group`,
  `limit` (1-500, default 50). The answer has `items` (summaries with `id`, `summary`,
  `price`, `available`, ...), `count` and `total`.

      {:ok, %{"items" => [best | _]}} = SproutsData.Tools.list(client, %{q: "ads a company is running", limit: 5})
  """
  @spec list(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def list(client, params \\ %{}, opts \\ []), do: get(client, "/tools/v1/tools", params, opts)

  @doc """
  One endpoint's full contract (`GET /tools/v1/tools/{area}/{name}`). Free.

  The answer includes `description`, `input_schema` (JSON Schema the input must match),
  `output_schema`, `example_output`, `price`, `latency`, `mode` (`"sync"` | `"async"`),
  `status`, `available` and `personal_data`.
  """
  @spec get(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def get(client, tool, opts \\ []),
    do: SproutsData.Resource.get(client, tool_path(tool), %{}, opts)

  @doc """
  Prices one run of an endpoint with this `input` (`POST /tools/v1/tools/{area}/{name}/quote`).
  Free.

  The answer has `runnable`, `not_runnable_reason`, `max_usd`, `price` and `available`.
  """
  @spec quote(SproutsData.Client.t(), String.t(), map(), keyword()) :: SproutsData.result()
  def quote(client, tool, input, opts \\ []),
    do: post(client, tool_path(tool) <> "/quote", %{input: input}, opts, idempotent: true)

  @doc """
  Runs an endpoint (`POST /tools/v1/runs`). `input` must match the endpoint's `input_schema`.

  ## Options

    * `:wait_seconds`: how long the server waits for the run to finish before answering
      (it caps this at 20). Without it, the answer comes back straight away.
    * plus the usual request options

  Answers with the run: `run_id`, `status`, `output` (once `succeeded`), `cost`
  (`charged_usd`, `price_usd`), `billable_units`, `latency_ms`, and `queue_position`/
  `queue_reason` while waiting. If it's still `queued` or `running`, follow it with
  `await_run/3`.

  Carries an automatic idempotency key, so a retried start returns the first run.
  Inputs are capped at 64 KiB (`413 request.too_large`).

      {:ok, run} = SproutsData.Tools.run(client, "anthropic/list-posts", %{"category" => "engineering"}, wait_seconds: 20)
  """
  @spec run(SproutsData.Client.t(), String.t(), map(), keyword()) :: SproutsData.result()
  def run(client, tool, input, opts \\ []) do
    {wait, opts} = Keyword.pop(opts, :wait_seconds)

    body =
      %{tool: tool, input: input}
      |> then(&if(wait, do: Map.put(&1, :wait_seconds, wait), else: &1))

    post(client, "/tools/v1/runs", body, opts, auto_idempotency: true)
  end

  @doc """
  Runs started by this credential, newest first, without output (`GET /tools/v1/runs`).
  Query: `tool`, `status`, `limit` (1-100), `cursor`.
  """
  @spec list_runs(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def list_runs(client, params \\ %{}, opts \\ []),
    do: SproutsData.Resource.get(client, "/tools/v1/runs", params, opts)

  @doc "Streams every run started by this credential, newest first."
  @spec stream_runs(SproutsData.Client.t(), SproutsData.params(), keyword()) :: Enumerable.t()
  def stream_runs(client, params \\ %{}, opts \\ []),
    do: query_stream(client, "/tools/v1/runs", params, opts)

  @doc "A run's status and, once `succeeded`, its `output` (`GET /tools/v1/runs/{run_id}`). Free."
  @spec get_run(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def get_run(client, run_id, opts \\ []),
    do: SproutsData.Resource.get(client, "/tools/v1/runs/#{seg(run_id)}", %{}, opts)

  @doc """
  A run's stored timeline (`GET /tools/v1/runs/{run_id}/events`). Free.

  This is a JSON list, not a stream: `%{"run_id" => ..., "items" => [%{"at" => ..., "type" => ..., "status" => ...}]}`.
  Types: `queued`, `starting`, `running`, `retry_scheduled`, `waiting`,
  `cancel_requested`, `finished`.
  """
  @spec run_events(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def run_events(client, run_id, opts \\ []),
    do: SproutsData.Resource.get(client, "/tools/v1/runs/#{seg(run_id)}/events", %{}, opts)

  @doc "Cancels a run (`POST /tools/v1/runs/{run_id}/cancel`). A run that has already ended fails with `409 tools.run_finished`."
  @spec cancel_run(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def cancel_run(client, run_id, opts \\ []),
    do: post(client, "/tools/v1/runs/#{seg(run_id)}/cancel", %{}, opts, idempotent: true)

  @doc "Deletes a run (`DELETE /tools/v1/runs/{run_id}`). Answers `{:ok, nil}`."
  @spec delete_run(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def delete_run(client, run_id, opts \\ []),
    do: delete(client, "/tools/v1/runs/#{seg(run_id)}", nil, opts)

  @doc """
  Polls `get_run/3` until the run ends, and answers with it. Check `run["status"]`.
  Options as `SproutsData.Agents.await_run/3`. The interval defaults to 2 s.
  """
  @spec await_run(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def await_run(client, run_id, opts \\ []) do
    SproutsData.Poll.until(
      fn -> get_run(client, run_id, Keyword.drop(opts, [:timeout, :interval, :on_progress])) end,
      &(&1["status"] in @terminal),
      Keyword.put_new(opts, :interval, 2_000)
    )
  end

  defp tool_path(tool) do
    case String.split(to_string(tool), "/", parts: 2) do
      [area, name] when area != "" and name != "" -> "/tools/v1/tools/#{seg(area)}/#{seg(name)}"
      _ -> raise ArgumentError, "tool must be \"area/name\", got: #{inspect(tool)}"
    end
  end
end
