if Code.ensure_loaded?(Jido.Action) do
  defmodule SproutsData.Jido.Actions.StartAgentRun do
    @moduledoc "Jido action for `SproutsData.Agents.start_run/3`. Result key: `:agent_run`."

    use SproutsData.Jido.Action,
      name: "sprouts_start_agent_run",
      result_key: :agent_run,
      description:
        "Start a SproutsData research agent that builds a list of companies or people matching a " <>
          "detailed brief. Takes minutes; returns a run_id to poll with sprouts_await_agent_run. " <>
          "Charged per run by effort tier; every call starts a new, separately charged run.",
      tags: ["agents"],
      schema: [
        query: [type: :string, required: true, doc: "The brief, up to 4000 characters."],
        category: [
          type: {:in, ["company", "person"]},
          default: "company",
          doc: "What the list holds."
        ],
        effort: [
          type: {:in, ~w(quick basic standard detailed maximum auto)},
          default: "standard",
          doc: "Depth (and price) of the research."
        ],
        criteria: [type: {:list, :string}, doc: "Up to 10 conditions every row must meet."],
        enrichments: [type: {:list, :string}, doc: "Up to 20 extra columns to fill in."],
        exclusion: [type: {:list, :string}, doc: "Ids to leave out (≤1000)."]
      ]

    @impl true
    def run(params, context) do
      body = body(params, [:query, :category, :effort, :criteria, :enrichments, :exclusion])
      context |> client() |> SproutsData.Agents.start_run(body) |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.GetAgentRun do
    @moduledoc "Jido action for `SproutsData.Agents.get_run/3`. Result key: `:agent_run`."

    use SproutsData.Jido.Action,
      name: "sprouts_get_agent_run",
      result_key: :agent_run,
      description: "Get an agent run's status and progress (stage, percent, eta_seconds, rows).",
      tags: ["agents"],
      schema: [run_id: [type: :string, required: true, doc: "The run_id."]]

    @impl true
    def run(%{run_id: id}, context),
      do: context |> client() |> SproutsData.Agents.get_run(id) |> reply(result_key())
  end

  defmodule SproutsData.Jido.Actions.AwaitAgentRun do
    @moduledoc """
    Waits up to `wait_ms` for an agent run to finish, then answers with its status (and the
    first page of results when it completed). Result key: `:agent_run`.

    `wait_ms` defaults to 25 s so the action fits `Jido.Exec`'s default 30 s timeout. To wait
    longer in one call, raise both: `Jido.Exec.run(action, %{run_id: id, wait_ms: 600_000}, ctx, timeout: 610_000)`.
    """

    use SproutsData.Jido.Action,
      name: "sprouts_await_agent_run",
      result_key: :agent_run,
      description:
        "Wait for an agent run to finish. Answers with status; if still running, call again. " <>
          "When completed, includes the first page of results.",
      tags: ["agents"],
      schema: [
        run_id: [type: :string, required: true, doc: "The run_id."],
        wait_ms: [type: :pos_integer, default: 25_000, doc: "How long to wait in this call."],
        results_limit: [type: :pos_integer, default: 25, doc: "Rows of the first results page."]
      ]

    @impl true
    def run(%{run_id: id} = params, context) do
      client = client(context)

      case SproutsData.Agents.await_run(client, id, timeout: params.wait_ms, interval: 3_000) do
        {:ok, %{"status" => "completed"} = run} ->
          with {:ok, page} <-
                 SproutsData.Agents.results(client, id, %{limit: params.results_limit}) do
            {:ok, Map.put(run, "results", page)}
          end
          |> reply(result_key())

        {:ok, run} ->
          reply({:ok, run}, result_key())

        {:error, %SproutsData.Error{code: "sdk.timeout", body: run}} ->
          reply({:ok, Map.put(run, "still_running", true)}, result_key())

        error ->
          reply(error, result_key())
      end
    end
  end

  defmodule SproutsData.Jido.Actions.AgentRunResults do
    @moduledoc "Jido action for `SproutsData.Agents.results/4`. Result key: `:agent_run_results`."

    use SproutsData.Jido.Action,
      name: "sprouts_agent_run_results",
      result_key: :agent_run_results,
      description: "Page through an agent run's rows.",
      tags: ["agents"],
      schema: [
        run_id: [type: :string, required: true, doc: "The run_id."],
        limit: [type: :pos_integer, default: 25, doc: "Rows per page, 1-100."],
        cursor: [type: :string, doc: "next_cursor from the previous page."]
      ]

    @impl true
    def run(%{run_id: id} = params, context) do
      context
      |> client()
      |> SproutsData.Agents.results(id, body(params, [:limit, :cursor]))
      |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.CancelAgentRun do
    @moduledoc "Jido action for `SproutsData.Agents.cancel_run/3`. Result key: `:agent_run`."

    use SproutsData.Jido.Action,
      name: "sprouts_cancel_agent_run",
      result_key: :agent_run,
      description: "Cancel an agent run.",
      tags: ["agents"],
      schema: [run_id: [type: :string, required: true, doc: "The run_id."]]

    @impl true
    def run(%{run_id: id}, context),
      do: context |> client() |> SproutsData.Agents.cancel_run(id) |> reply(result_key())
  end
end
