# Testing your code

There are no test keys, so tests against the live API cost money. Stub the HTTP layer
instead. The client passes `:req_options` to every request, so you can plug in
[`Req.Test`](https://hexdocs.pm/req/Req.Test.html).

## Setup

Add Plug for tests:

```elixir
{:plug, "~> 1.16", only: :test}
```

Build test clients with a `Req.Test` plug, and no retry delay:

```elixir
# test/support/sprouts_stub.ex
defmodule MyApp.SproutsStub do
  def client do
    SproutsData.new(
      api_key: "sk_dsp_live_test",
      retry_base_delay_ms: 1,
      req_options: [plug: {Req.Test, __MODULE__}]
    )
  end
end
```

Make your code take the client as an argument (or read it from config), so tests can pass
the stub:

```elixir
# config/test.exs
config :sprouts_data, api_key: "sk_dsp_live_test", req_options: [plug: {Req.Test, MyApp.SproutsStub}]
```

With the config route, `SproutsData.new()` and every Jido action pick up the stub with no
code changes.

## Stubbing answers

```elixir
test "finds accounts" do
  Req.Test.stub(MyApp.SproutsStub, fn conn ->
    assert conn.request_path == "/v1/search"
    Req.Test.json(conn, %{
      "results" => [%{"id" => "acme.com", "domain" => "acme.com", "category" => "company"}],
      "total" => 1,
      "has_more" => false,
      "meta" => %{"charged_usd" => "0.005"}
    })
  end)

  assert {:ok, ["acme.com"]} = MyApp.Accounts.find(MyApp.SproutsStub.client(), "dental software")
end
```

Read the request body to assert on what your code sent:

```elixir
Req.Test.stub(MyApp.SproutsStub, fn conn ->
  {:ok, body, conn} = Plug.Conn.read_body(conn)
  assert %{"category" => "company"} = Jason.decode!(body)
  Req.Test.json(conn, %{"results" => [], "has_more" => false})
end)
```

## Stubbing errors

Send problem details with the status and code you want to exercise:

```elixir
Req.Test.stub(MyApp.SproutsStub, fn conn ->
  conn
  |> Plug.Conn.put_resp_content_type("application/problem+json")
  |> Plug.Conn.send_resp(402, Jason.encode!(%{
    code: "credits.insufficient", status: 402, title: "Insufficient credits",
    extra: %{available_usd: "0.10", required_usd: "1.00"}
  }))
end)
```

Retries happen in tests too. A stubbed `503` is retried `max_retries` times, so stub a
sequence, or set `max_retries: 0` on the test client when you want the error straight away.

## Stubbing event streams

```elixir
Req.Test.stub(MyApp.SproutsStub, fn conn ->
  conn
  |> Plug.Conn.put_resp_content_type("text/event-stream")
  |> Plug.Conn.send_resp(200, """
  id: 1
  event: progress
  data: {"stage":"filling","percent":50}

  id: 2
  event: run.done
  data: {"status":"completed"}

  """)
end)

assert [%{event: "progress"}, %{event: "run.done"}] =
         client |> SproutsData.Agents.events("run_1") |> Enum.to_list()
```

## Processes and async tests

`Req.Test` stubs belong to the test process. They also work in processes the test starts
with `Task` (via `$callers`), which covers `Jido.Exec.run/3` and `Task.async_stream/3`.
For other processes (a GenServer started elsewhere), call
`Req.Test.allow(MyApp.SproutsStub, self(), pid)`.

## A live smoke test

For the occasional check against the real API, tag the test and keep it out of the
default run:

```elixir
@tag :live
test "balance is readable" do
  assert {:ok, %{"balance_usd" => _}} = SproutsData.Credits.get(SproutsData.new())
end
```

```elixir
# test/test_helper.exs
ExUnit.start(exclude: [:live])
```

Run it with `SPROUTS_API_KEY=... mix test --only live`. Stick to free routes (balance,
quotes, catalog, filter values) where you can.
