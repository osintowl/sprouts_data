if Code.ensure_loaded?(Jido.Agent) do
  defmodule SproutsData.Jido.ResearchAgent do
    @moduledoc """
    Example agent with the SproutsData plugin.

        agent = SproutsData.Jido.ResearchAgent.new()

        {agent, []} =
          SproutsData.Jido.ResearchAgent.cmd(agent, [
            {SproutsData.Jido.Actions.Search, %{category: "company", query: "vertical SaaS for dentists", limit: 5}},
            {SproutsData.Jido.Actions.GetBalance, %{}}
          ])

        agent.state.search["results"]
        agent.state.credits["balance_usd"]

    Each action's answer lands in state under its result key (`:search`, `:credits`,
    `:agent_run`, ...), replacing the previous answer of the same kind. A failed action
    produces a `Jido.Agent.Directive.Error` instead.

    Run it as a process with `Jido.AgentServer` and send signals such as
    `"sprouts_data.search"`; see `SproutsData.Jido.Plugin`.
    """

    use Jido.Agent,
      name: "sprouts_research_agent",
      description: "Researches companies and people with SproutsData.",
      tags: ["sprouts_data"],
      plugins: [SproutsData.Jido.Plugin]
  end
end
