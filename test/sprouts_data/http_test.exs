defmodule SproutsData.HTTPTest do
  use ExUnit.Case, async: true
  import SproutsData.TestStub
  alias SproutsData.{Error, Search, Agents}

  setup do
    pid = self()
    {:ok, pid: pid, client: client()}
  end

  test "sends auth, json and an auto idempotency key on billed reads", %{pid: pid, client: client} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)

      json(conn, %{results: [%{id: "stripe.com"}], has_more: false, meta: %{charged_usd: "0.005"}})
    end)

    assert {:ok, page} = Search.search(client, category: "company", query: "payments")
    assert SproutsData.charged_usd(page) == "0.005"

    assert_received {:req, "POST", "/v1/search", body, headers, _}
    assert body == %{"category" => "company", "query" => "payments"}
    assert headers["x-api-key"] == "sk_dsp_live_test"
    assert headers["content-type"] =~ "application/json"
    assert "sdk-" <> _ = headers["idempotency-key"]
  end

  test "caller-provided idempotency key wins; agent runs get none", %{pid: pid, client: client} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)
      json(conn, 202, %{run_id: "run_1", status: "pending"})
    end)

    Search.search(client, %{query: "x"}, idempotency_key: "mine-1")
    assert_received {:req, _, "/v1/search", _, %{"idempotency-key" => "mine-1"}, _}

    assert {:ok, %{"run_id" => "run_1"}} = Agents.start_run(client, %{query: "x"})
    assert_received {:req, "POST", "/v1/agents/runs", _, headers, _}
    refute Map.has_key?(headers, "idempotency-key")
  end

  test "parses problem+json errors", %{client: client} do
    stub(fn conn ->
      problem(conn, 402, "credits.insufficient", %{
        request_id: "req_9",
        extra: %{available_usd: "0.10", required_usd: "1.00"}
      })
    end)

    assert {:error, %Error{} = e} = Search.search(client, %{query: "x"})
    assert e.status == 402
    assert e.code == "credits.insufficient"
    assert e.extra["required_usd"] == "1.00"
    assert e.request_id == "req_9"
    assert Exception.message(e) =~ "credits.insufficient"
  end

  test "retries 503 and 429 (honoring Retry-After) for any route", %{pid: pid, client: client} do
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    stub(fn conn ->
      {conn, _} = report(conn, pid)

      case Agent.get_and_update(counter, &{&1, &1 + 1}) do
        0 ->
          conn
          |> Plug.Conn.put_resp_header("retry-after", "0")
          |> problem(429, "quota.burst_exceeded")

        1 ->
          problem(conn, 503, "service.overloaded")

        _ ->
          json(conn, 202, %{run_id: "run_1"})
      end
    end)

    assert {:ok, %{"run_id" => "run_1"}} = Agents.start_run(client, %{query: "x"})
    assert Agent.get(counter, & &1) == 3
  end

  test "never retries a 504 on an agent-run start (could start a second run)", %{client: client} do
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    stub(fn conn ->
      Agent.update(counter, &(&1 + 1))
      problem(conn, 504, "upstream.timeout")
    end)

    assert {:error, %Error{code: "upstream.timeout"}} = Agents.start_run(client, %{query: "x"})
    assert Agent.get(counter, & &1) == 1
  end

  test "retries a 504 on a billed read with the same idempotency key", %{pid: pid, client: client} do
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    stub(fn conn ->
      {conn, _} = report(conn, pid)

      if Agent.get_and_update(counter, &{&1, &1 + 1}) == 0,
        do: problem(conn, 504, "upstream.timeout"),
        else: json(conn, %{results: []})
    end)

    assert {:ok, _} = Search.search(client, %{query: "x"})
    assert_received {:req, _, _, _, %{"idempotency-key" => key1}, _}
    assert_received {:req, _, _, _, %{"idempotency-key" => key2}, _}
    assert key1 == key2
  end

  test "gives up when Retry-After exceeds max_retry_delay_ms" do
    client = client(max_retry_delay_ms: 1_000)
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    stub(fn conn ->
      Agent.update(counter, &(&1 + 1))
      problem(conn, 429, "quota.burst_exceeded", %{extra: %{retry_after: 60}})
    end)

    assert {:error, %Error{code: "quota.burst_exceeded", retry_after_ms: 60_000}} =
             Search.search(client, %{query: "x"})

    assert Agent.get(counter, & &1) == 1
  end

  test "query params drop nils and path segments are escaped", %{pid: pid, client: client} do
    stub(fn conn ->
      {conn, _} = report(conn, pid)
      json(conn, %{values: []})
    end)

    SproutsData.Search.filter_values(client, "sub industry", %{search: "pay", page: nil})
    assert_received {:req, "GET", "/v1/search/filters/sub%20industry", nil, _, "search=pay"}
  end

  test "raw: true returns the full response", %{client: client} do
    stub(fn conn ->
      conn |> Plug.Conn.put_resp_header("x-request-id", "rid") |> json(%{ok: true})
    end)

    assert {:ok, %SproutsData.Response{status: 200, request_id: "rid", body: %{"ok" => true}}} =
             SproutsData.Credits.get(client, raw: true)
  end

  test "missing api key raises" do
    System.delete_env("SPROUTS_API_KEY")
    assert_raise ArgumentError, ~r/no SproutsData API key/, fn -> SproutsData.new() end
  end

  test "inspect masks the key", %{client: client} do
    refute inspect(client) =~ "sk_dsp_live_test"
  end
end
