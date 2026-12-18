if Code.ensure_loaded?(Jido.Plugin) do
  defmodule SproutsData.Jido.Plugin do
    @moduledoc """
    A `Jido.Plugin` that gives an agent every SproutsData action and routes signals to them.

        use Jido.Agent, name: "my_agent", plugins: [SproutsData.Jido.Plugin]

    Signal routes (prefix `sprouts_data.`): `search`, `filter_values`, `similar`,
    `lookup.companies`, `lookup.people`, `lookup.documents`, `relationships.ask`,
    `relationships.connections`, `relationships.reach`, `relationships.institutions`,
    `org_chart`, `org_chart.people`, `agent_run.start`, `agent_run.get`, `agent_run.await`,
    `agent_run.results`, `agent_run.cancel`, `enrich`, `enrichment_job.start`,
    `enrichment_job.get`, `enrichment_job.results`, `lists.list`, `lists.create`,
    `lists.add_items`, `lists.items`, `credits.balance`, `credits.quote`, `endpoints.search`,
    `endpoints.get`, `endpoints.run`, `endpoints.get_run`.

    Plugin state (under `:sprouts_data`) has one key, `:client`: `nil` (use app config /
    `SPROUTS_API_KEY`), keyword options for `SproutsData.new/1`, or a client. Set it with the
    plugin config, e.g. `{SproutsData.Jido.Plugin, %{client: [max_retries: 4]}}`. Prefer
    config/env for the API key so it doesn't sit in agent state.
    """

    alias SproutsData.Jido.Actions

    use Jido.Plugin,
      name: "sprouts_data",
      state_key: :sprouts_data,
      description:
        "SproutsData search, lookups, relationships, org charts, agent runs, enrichment and endpoints.",
      category: "data",
      tags: ["sprouts_data", "gtm", "data"],
      capabilities: [:company_search, :people_search, :enrichment, :research_agent],
      actions: SproutsData.Jido.actions(),
      schema: Zoi.object(%{client: Zoi.any() |> Zoi.optional()}),
      signal_routes: [
        {"search", Actions.Search},
        {"filter_values", Actions.FilterValues},
        {"similar", Actions.Similar},
        {"lookup.companies", Actions.LookupCompanies},
        {"lookup.people", Actions.LookupPeople},
        {"lookup.documents", Actions.LookupDocuments},
        {"relationships.ask", Actions.AskRelationships},
        {"relationships.connections", Actions.FindConnections},
        {"relationships.reach", Actions.Reach},
        {"relationships.institutions", Actions.SharedInstitutions},
        {"org_chart", Actions.OrgChart},
        {"org_chart.people", Actions.OrgChartPeople},
        {"agent_run.start", Actions.StartAgentRun},
        {"agent_run.get", Actions.GetAgentRun},
        {"agent_run.await", Actions.AwaitAgentRun},
        {"agent_run.results", Actions.AgentRunResults},
        {"agent_run.cancel", Actions.CancelAgentRun},
        {"enrich", Actions.Enrich},
        {"enrichment_job.start", Actions.StartEnrichmentJob},
        {"enrichment_job.get", Actions.GetEnrichmentJob},
        {"enrichment_job.results", Actions.EnrichmentJobResults},
        {"lists.list", Actions.ListLists},
        {"lists.create", Actions.CreateList},
        {"lists.add_items", Actions.AddListItems},
        {"lists.items", Actions.ListItems},
        {"credits.balance", Actions.GetBalance},
        {"credits.quote", Actions.QuoteCost},
        {"endpoints.search", Actions.SearchTools},
        {"endpoints.get", Actions.GetTool},
        {"endpoints.run", Actions.RunTool},
        {"endpoints.get_run", Actions.GetToolRun}
      ]

    @impl Jido.Plugin
    def mount(_agent, config) do
      # Only set the client when configured, so a client given in the agent's initial
      # state (`new(state: %{sprouts_data: %{client: ...}})`) is kept.
      case config[:client] || config["client"] do
        nil -> {:ok, nil}
        client -> {:ok, %{client: client}}
      end
    end
  end
end
