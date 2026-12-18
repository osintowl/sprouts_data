defmodule SproutsData.JidoTest do
  use ExUnit.Case, async: true
  import SproutsData.TestStub
  alias SproutsData.Jido.Actions

  setup do
    {:ok, pid: self(), ctx: %{sprouts_data: client()}}
  end

  test "Search action calls the API and answers under :search", %{pid: pid, ctx: ctx} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)
      json(conn, %{results: [%{id: "stripe.com"}], has_more: false})
    end)

    assert {:ok, %{search: %{"results" => [%{"id" => "stripe.com"}]}}} =
             Jido.Exec.run(Actions.Search, %{query: "payments", category: "company"}, ctx)

    assert_received {:req, "POST", "/v1/search", body, _, _}
    assert body == %{"query" => "payments", "category" => "company", "limit" => 10}
  end

  test "Jido.Exec does not retry SDK errors (no double charge)", %{ctx: ctx} do
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    stub(fn conn ->
      Agent.update(counter, &(&1 + 1))
      problem(conn, 504, "upstream.timeout")
    end)

    assert {:error, %SproutsData.Error{code: "upstream.timeout"}} =
             Jido.Exec.run(Actions.StartAgentRun, %{query: "x"}, ctx, max_retries: 3, backoff: 1)

    assert Agent.get(counter, & &1) == 1
  end

  test "invalid params are rejected before any request", %{ctx: ctx} do
    stub(fn _conn -> flunk("should not be called") end)
    assert {:error, _} = Jido.Exec.run(Actions.StartAgentRun, %{effort: "huge"}, ctx)
  end

  test "Similar and connections map plain strings to company objects", %{pid: pid, ctx: ctx} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)
      json(conn, %{results: []})
    end)

    Jido.Exec.run(Actions.Similar, %{anchors: ["a.com", "b.com"]}, ctx)

    assert_received {:req, _, "/v1/similar",
                     %{"anchors" => [%{"value" => "a.com"}, %{"value" => "b.com"}]}, _, _}

    Jido.Exec.run(Actions.Reach, %{person_li_url: "li/jane", target_company: "c.com"}, ctx)

    assert_received {:req, _, "/v1/relationships/reach",
                     %{
                       "person" => %{"li_url" => "li/jane"},
                       "target_company" => %{"value" => "c.com"}
                     }, _, _}
  end

  test "AwaitAgentRun returns still_running instead of failing", %{ctx: ctx} do
    stub(fn conn -> json(conn, %{run_id: "r", status: "running"}) end)

    assert {:ok, %{agent_run: %{"status" => "running", "still_running" => true}}} =
             Jido.Exec.run(Actions.AwaitAgentRun, %{run_id: "r", wait_ms: 10}, ctx)
  end

  test "AwaitAgentRun includes first results page when completed", %{ctx: ctx} do
    stub(fn conn ->
      case conn.request_path do
        "/v1/agents/runs/r" -> json(conn, %{run_id: "r", status: "completed"})
        "/v1/agents/runs/r/results" -> json(conn, %{results: [%{id: 1}], has_more: false})
      end
    end)

    assert {:ok, %{agent_run: %{"status" => "completed", "results" => %{"results" => [_]}}}} =
             Jido.Exec.run(Actions.AwaitAgentRun, %{run_id: "r", wait_ms: 10}, ctx)
  end

  test "tool definitions and run_tool from LLM-style JSON arguments", %{pid: pid, ctx: ctx} do
    tools = SproutsData.Jido.tools()
    assert length(tools) == length(SproutsData.Jido.actions())
    names = Enum.map(tools, &(&1[:name] || &1["name"]))
    assert "sprouts_search" in names
    assert names == Enum.uniq(names)

    stub(fn conn ->
      {conn, _} = report(conn, pid)
      json(conn, %{balance_usd: "12.50"})
    end)

    assert {:ok, %{credits: %{"balance_usd" => "12.50"}}} =
             SproutsData.Jido.run_tool("sprouts_get_balance", "{}", ctx)

    assert {:error, {:unknown_tool, "nope"}} = SproutsData.Jido.run_tool("nope", %{}, ctx)
  end

  test "agent cmd merges results into state under each result key", %{pid: pid} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)

      case conn.request_path do
        "/v1/search" -> json(conn, %{results: [%{id: "x"}]})
        "/v1/credits" -> json(conn, %{balance_usd: "3.00"})
      end
    end)

    agent = SproutsData.Jido.ResearchAgent.new(state: %{sprouts_data: %{client: client()}})

    {agent, directives} =
      SproutsData.Jido.ResearchAgent.cmd(agent, [
        {Actions.Search, %{query: "q"}},
        {Actions.GetBalance, %{}}
      ])

    assert directives == []
    assert agent.state.search["results"] == [%{"id" => "x"}]
    assert agent.state.credits["balance_usd"] == "3.00"
  end

  test "plugin exposes every action and routes" do
    assert Enum.sort(SproutsData.Jido.Plugin.actions()) == Enum.sort(SproutsData.Jido.actions())
    routed = SproutsData.Jido.Plugin.signal_routes() |> Enum.map(&elem(&1, 1)) |> Enum.uniq()
    assert Enum.sort(routed) == Enum.sort(SproutsData.Jido.actions())
  end

  test "run_tool accepts string-keyed JSON arguments from a model", %{pid: pid, ctx: ctx} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)
      json(conn, %{values: [%{value: "germany"}]})
    end)

    assert {:ok, %{filter_values: %{"values" => [_]}}} =
             SproutsData.Jido.run_tool(
               "sprouts_list_filter_values",
               ~s({"name":"country","search":"germ","unknown_key":1}),
               ctx
             )

    assert_received {:req, "GET", "/v1/search/filters/country", _, _, "search=germ"}

    assert {:ok, _} =
             SproutsData.Jido.run_tool(
               "sprouts_similar_companies",
               %{"anchors" => ["a.com"]},
               ctx
             )

    assert_received {:req, "POST", "/v1/similar", %{"anchors" => [%{"value" => "a.com"}]}, _, _}
  end

  test "tool_schemas are JSON-encodable function definitions" do
    schemas = SproutsData.Jido.tool_schemas()
    assert length(schemas) == 31
    assert {:ok, _} = Jason.encode(schemas)

    search = Enum.find(schemas, &(&1["name"] == "sprouts_search"))
    assert search["parameters"]["type"] == "object"
    assert "query" in Map.keys(search["parameters"]["properties"])
  end
end
