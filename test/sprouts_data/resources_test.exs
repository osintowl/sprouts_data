defmodule SproutsData.ResourcesTest do
  use ExUnit.Case, async: true
  import SproutsData.TestStub
  alias SproutsData.{Agents, Entities, Exports, Search, Tools, Enrichment, Lists}

  setup do
    {:ok, pid: self(), client: client()}
  end

  test "stream pages lazily by resending the body with cursor", %{pid: pid, client: client} do
    stub(fn conn ->
      {conn, body} = report(conn, pid)

      case body["cursor"] do
        nil -> json(conn, %{results: [%{id: 1}, %{id: 2}], has_more: true, next_cursor: "c2"})
        "c2" -> json(conn, %{results: [%{id: 3}], has_more: true, next_cursor: "c3"})
        "c3" -> json(conn, %{results: [%{id: 4}], has_more: false, next_cursor: nil})
      end
    end)

    assert [1, 2, 3] ==
             client
             |> Search.stream(%{query: "x", limit: 2})
             |> Enum.take(3)
             |> Enum.map(& &1["id"])

    assert_received {:req, _, _, %{"query" => "x"} = b1, h1, _}
    assert_received {:req, _, _, %{"cursor" => "c2", "query" => "x", "limit" => 2}, h2, _}
    refute_received {:req, _, _, _, _, _}
    refute Map.has_key?(b1, "cursor")
    # Each page is a separate billed request, so each gets its own key.
    refute h1["idempotency-key"] == h2["idempotency-key"]

    assert 4 == client |> Search.stream(%{query: "x"}) |> Enum.count()
  end

  test "query-paged streams stop at null next_cursor", %{pid: pid, client: client} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)

      case conn.query_params["cursor"] do
        nil -> json(conn, %{results: [%{id: "a"}], next_cursor: "n"})
        "n" -> json(conn, %{results: [%{id: "b"}], next_cursor: nil})
      end
    end)

    assert ["a", "b"] == client |> SproutsData.Usage.stream_history() |> Enum.map(& &1["id"])
  end

  test "stream raises on a failed page", %{client: client} do
    stub(fn conn -> problem(conn, 422, "pagination.cursor_expired") end)

    assert_raise SproutsData.Error, ~r/cursor_expired/, fn ->
      client |> Search.stream(%{query: "x"}) |> Enum.to_list()
    end
  end

  test "entity lookups wrap a bare id list and route by kind", %{pid: pid, client: client} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)
      json(conn, %{results: [], total: 0})
    end)

    Entities.companies(client, ["stripe.com"])
    assert_received {:req, "POST", "/v1/entities/companies", %{"ids" => ["stripe.com"]}, _, _}

    Entities.market_reports(client, %{ids: ["x"], by: "name"})
    assert_received {:req, "POST", "/v1/entities/market-reports", %{"by" => "name"}, _, _}

    assert_raise ArgumentError, fn -> Entities.lookup(client, :nope, ["x"]) end
  end

  test "await_run polls until terminal", %{client: client} do
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    stub(fn conn ->
      n = Agent.get_and_update(counter, &{&1, &1 + 1})
      status = if n < 2, do: "running", else: "completed"
      json(conn, %{run_id: "r", status: status, progress: %{stage: "filling"}})
    end)

    assert {:ok, %{"status" => "completed"}} = Agents.await_run(client, "r", interval: 1)
    assert Agent.get(counter, & &1) == 3
  end

  test "await_run times out with sdk.timeout", %{client: client} do
    stub(fn conn -> json(conn, %{status: "running"}) end)

    assert {:error, %SproutsData.Error{code: "sdk.timeout", body: %{"status" => "running"}}} =
             Agents.await_run(client, "r", interval: 5, timeout: 20)
  end

  test "agent run events stream parses SSE and stops at run.done", %{pid: pid, client: client} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)

      conn
      |> Plug.Conn.put_resp_content_type("text/event-stream")
      |> Plug.Conn.send_resp(200, """
      : heartbeat

      id: 1
      event: progress
      data: {"stage":"planning","percent":10}

      id: 2
      event: run.done
      data: {"status":"completed"}

      id: 3
      event: progress
      data: {"ignored":true}

      """)
    end)

    events = client |> Agents.events("run_1", last_event_id: "0") |> Enum.to_list()

    assert [
             %SproutsData.SSE.Event{id: "1", event: "progress", data: %{"percent" => 10}},
             %SproutsData.SSE.Event{id: "2", event: "run.done"}
           ] = events

    assert_received {:req, "GET", "/v1/agents/runs/run_1/events", _, headers, _}
    assert headers["accept"] == "text/event-stream"
    assert headers["last-event-id"] == "0"
  end

  test "event stream raises the API error when it can't open", %{client: client} do
    stub(fn conn -> problem(conn, 404, "agents.run_not_found") end)

    assert_raise SproutsData.Error, ~r/agents.run_not_found/, fn ->
      client |> Agents.events("missing") |> Enum.to_list()
    end
  end

  test "SSE parser keeps partial frames", _ do
    {[], rest} = SproutsData.SSE.parse("id: 1\nevent: progress\ndata: {\"a\"")
    {[event], ""} = SproutsData.SSE.parse(rest <> ":1}\r\n\r\n")
    assert event.data == %{"a" => 1}
  end

  test "small exports return CSV with billing headers; large ones a job", %{client: client} do
    stub(fn conn ->
      case conn.request_path do
        "/v1/search/export" ->
          conn
          |> Plug.Conn.put_resp_content_type("text/csv")
          |> Plug.Conn.put_resp_header("x-export-row-count", "2")
          |> Plug.Conn.put_resp_header("x-charged-usd", "0.02")
          |> Plug.Conn.send_resp(200, "id,name\n1,a\n")

        "/v1/lists/L1/export" ->
          json(conn, 202, %{job_id: "j1", status: "queued"})
      end
    end)

    assert {:ok, %Exports.CSV{data: "id,name\n1,a\n", row_count: 2, charged_usd: "0.02"}} =
             Exports.export_search(client, %{items: [%{category: "company", id: "a.com"}]})

    assert {:ok, {:job, %{"job_id" => "j1"}}} = Exports.export_list(client, "L1")
  end

  test "enrichment jobs always carry an idempotency key", %{pid: pid, client: client} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)
      json(conn, 202, %{job_id: "j"})
    end)

    Enrichment.create_job(client(auto_idempotency: false), %{
      fields: ["EMAIL"],
      items: [%{linkedin_url: "x"}]
    })

    assert_received {:req, "POST", "/v1/enrichment/jobs", _, %{"idempotency-key" => "sdk-" <> _},
                     _}

    Enrichment.create_job(client, %{fields: ["EMAIL"], items: []}, idempotency_key: "batch-7")
    assert_received {:req, _, _, _, %{"idempotency-key" => "batch-7"}, _}
  end

  test "tools split area/name and build run bodies", %{pid: pid, client: client} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)
      json(conn, %{status: "succeeded", output: %{}})
    end)

    Tools.get(client, "amazon/product")
    assert_received {:req, "GET", "/tools/v1/tools/amazon/product", _, _, _}

    Tools.run(client, "amazon/product", %{asin: "B1"}, wait_seconds: 5)

    assert_received {:req, "POST", "/tools/v1/runs",
                     %{
                       "tool" => "amazon/product",
                       "input" => %{"asin" => "B1"},
                       "wait_seconds" => 5
                     }, _, _}

    assert_raise ArgumentError, fn -> Tools.get(client, "bad") end
  end

  test "list item routes", %{pid: pid, client: client} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)
      json(conn, %{ok: true})
    end)

    Lists.rename(client, "L1", "New")
    assert_received {:req, "PATCH", "/v1/lists/L1", %{"name" => "New"}, _, _}

    Lists.remove_items(client, "L1", [%{category: "company", id: "a"}])
    assert_received {:req, "DELETE", "/v1/lists/L1/items", %{"items" => [_]}, _, _}
  end

  test "Entities.follow uses a search row's lookup_ref", %{pid: pid, client: client} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)
      json(conn, %{results: [%{found: true}]})
    end)

    row = %{
      "id" => "4eb3ef831585c102",
      "lookup_ref" => %{
        "by" => "li_url",
        "id" => "linkedin.com/in/x",
        "route" => "/v1/entities/people"
      }
    }

    assert {:ok, _} = Entities.follow(client, row)

    assert_received {:req, "POST", "/v1/entities/people",
                     %{"ids" => ["linkedin.com/in/x"], "by" => "li_url"}, _, _}

    assert_raise ArgumentError, fn -> Entities.follow(client, %{"id" => "x"}) end
  end
end
