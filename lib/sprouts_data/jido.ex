if Code.ensure_loaded?(Jido.Action) do
  defmodule SproutsData.Jido do
    @moduledoc """
    [Jido](https://hex.pm/packages/jido) integration: every main SproutsData operation as a
    `Jido.Action`, a `Jido.Plugin` that bundles them, an example agent, and helpers for
    LLM tool calling.

    **Guide:** [Jido and AI agents](jido.md).

    Compiled only when `:jido` is in your dependencies.

    ## Run an action directly

        {:ok, %{search: page}} =
          Jido.Exec.run(
            SproutsData.Jido.Actions.Search,
            %{query: "payments companies in Germany", category: "company"},
            %{sprouts_data: SproutsData.new()}
          )

    ## Give an agent the actions

        defmodule MyApp.ProspectingAgent do
          use Jido.Agent,
            name: "prospecting_agent",
            plugins: [SproutsData.Jido.Plugin]
        end

        agent = MyApp.ProspectingAgent.new()
        {agent, _directives} = MyApp.ProspectingAgent.cmd(agent, {SproutsData.Jido.Actions.Search, %{query: "..."}})
        agent.state.search

    With `Jido.AgentServer` the plugin also routes signals `"sprouts_data.<route>"`
    (e.g. `"sprouts_data.search"`) to the matching action; see `SproutsData.Jido.Plugin`.

    ## LLM tools

    * `tool_schemas/1`: JSON-ready definitions (`"name"`, `"description"`, `"parameters"`)
      for any function-calling model API
    * `run_tool/4`: runs a model's tool call (a name plus JSON arguments)
    * `actions/0` and `read_only_actions/0`: the modules themselves, e.g. for `jido_ai`'s
      `tools:` option
    * `tools/1`: Jido's own tool format, for libraries that consume it

    Example loop step:

        tools = SproutsData.Jido.tool_schemas(SproutsData.Jido.read_only_actions())
        # ...send `tools` with your model request; for each tool call it returns:
        {:ok, result} = SproutsData.Jido.run_tool(call.name, call.arguments)
        Jason.encode!(result)   # the tool result to send back

    The client comes from the action context, then app config. See `SproutsData.Jido.Action`.
    When an LLM framework retries tool calls, set its tool timeout to at least 60 s and its
    retries to 0. See the [guide](jido.md#with-jido_ai).
    """

    alias SproutsData.Jido.Actions

    @actions [
      Actions.Search,
      Actions.FilterValues,
      Actions.Similar,
      Actions.LookupCompanies,
      Actions.LookupPeople,
      Actions.LookupDocuments,
      Actions.AskRelationships,
      Actions.FindConnections,
      Actions.Reach,
      Actions.SharedInstitutions,
      Actions.OrgChart,
      Actions.OrgChartPeople,
      Actions.StartAgentRun,
      Actions.GetAgentRun,
      Actions.AwaitAgentRun,
      Actions.AgentRunResults,
      Actions.CancelAgentRun,
      Actions.Enrich,
      Actions.StartEnrichmentJob,
      Actions.GetEnrichmentJob,
      Actions.EnrichmentJobResults,
      Actions.ListLists,
      Actions.CreateList,
      Actions.AddListItems,
      Actions.ListItems,
      Actions.GetBalance,
      Actions.QuoteCost,
      Actions.SearchTools,
      Actions.GetTool,
      Actions.RunTool,
      Actions.GetToolRun
    ]

    @read_only [
      Actions.Search,
      Actions.FilterValues,
      Actions.Similar,
      Actions.LookupCompanies,
      Actions.LookupPeople,
      Actions.LookupDocuments,
      Actions.AskRelationships,
      Actions.FindConnections,
      Actions.Reach,
      Actions.SharedInstitutions,
      Actions.OrgChart,
      Actions.OrgChartPeople,
      Actions.GetAgentRun,
      Actions.AgentRunResults,
      Actions.ListLists,
      Actions.ListItems,
      Actions.GetBalance,
      Actions.QuoteCost,
      Actions.SearchTools,
      Actions.GetTool
    ]

    @doc "All SproutsData action modules."
    @spec actions() :: [module()]
    def actions, do: @actions

    @doc """
    Actions that don't start jobs, runs or write to the workspace. They can still be billed
    (search, lookups, relationships, org chart). A safer default toolset for an autonomous LLM.
    """
    @spec read_only_actions() :: [module()]
    def read_only_actions, do: @read_only

    @doc """
    Jido tool definitions for `actions` (default: all), as returned by each action's
    `to_tool/0`: maps with `:name`, `:description`, `:parameters_schema` (JSON Schema) and
    `:function` (a closure that runs the action).

    Use these with libraries that consume Jido tools. To send definitions to a model API
    yourself, use `tool_schemas/1`, since the closure isn't serializable.
    """
    @spec tools([module()]) :: [map()]
    def tools(actions \\ @actions), do: Enum.map(actions, & &1.to_tool())

    @doc """
    JSON-ready tool definitions for `actions` (default: all): string-keyed maps with
    `"name"`, `"description"` and `"parameters"` (a JSON Schema object).

    That's the OpenAI-style function shape. For the Anthropic Messages API, rename
    `"parameters"` to `"input_schema"`:

        tools =
          SproutsData.Jido.read_only_actions()
          |> SproutsData.Jido.tool_schemas()
          |> Enum.map(fn t -> %{"name" => t["name"], "description" => t["description"], "input_schema" => t["parameters"]} end)

    Run the model's calls with `run_tool/4`.
    """
    @spec tool_schemas([module()]) :: [map()]
    def tool_schemas(actions \\ @actions) do
      Enum.map(actions, fn action ->
        tool = action.to_tool()

        %{
          "name" => tool.name,
          "description" => tool.description,
          "parameters" => tool.parameters_schema
        }
      end)
    end

    @doc "Finds the action module for a tool name, e.g. `\"sprouts_search\"`."
    @spec action_for_tool(String.t()) :: {:ok, module()} | :error
    def action_for_tool(name) do
      case Enum.find(@actions, &(&1.name() == name)) do
        nil -> :error
        action -> {:ok, action}
      end
    end

    @doc """
    Runs the action behind an LLM tool call. `arguments` may be a JSON string or a map with
    string keys, as models produce them. Extra `exec_opts` go to `Jido.Exec.run/4`.
    """
    @spec run_tool(String.t(), String.t() | map(), map(), keyword()) ::
            Jido.Exec.exec_result() | {:error, {:unknown_tool | :invalid_arguments, String.t()}}
    def run_tool(name, arguments, context \\ %{}, exec_opts \\ []) do
      with {:ok, action} <- action_for_tool(name) |> tag(:unknown_tool, name),
           {:ok, args} <- decode_args(arguments) do
        args = atomize_schema_keys(args, action)
        Jido.Exec.run(action, args, context, Keyword.put_new(exec_opts, :max_retries, 0))
      end
    end

    # Models send string keys; Jido validates against the atom keys of the action schema.
    # Only top-level keys the schema declares are converted (no new atoms are created);
    # nested maps stay string-keyed, since they go straight into the JSON body.
    defp atomize_schema_keys(args, action) do
      known = Map.new(Keyword.keys(action.schema()), &{Atom.to_string(&1), &1})

      Map.new(args, fn
        {k, v} when is_binary(k) -> {Map.get(known, k, k), v}
        pair -> pair
      end)
    end

    defp tag(:error, reason, value), do: {:error, {reason, value}}
    defp tag(ok, _, _), do: ok

    defp decode_args(args) when is_map(args), do: {:ok, args}
    defp decode_args(""), do: {:ok, %{}}

    defp decode_args(json) when is_binary(json) do
      case Jason.decode(json) do
        {:ok, %{} = map} -> {:ok, map}
        _ -> {:error, {:invalid_arguments, json}}
      end
    end
  end
end
