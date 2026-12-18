defmodule SproutsData.TestStub do
  @moduledoc false
  import Plug.Conn

  def client(opts \\ []) do
    SproutsData.new(
      Keyword.merge(
        [
          api_key: "sk_dsp_live_test",
          retry_base_delay_ms: 1,
          req_options: [plug: {Req.Test, __MODULE__}]
        ],
        opts
      )
    )
  end

  def stub(fun), do: Req.Test.stub(__MODULE__, fun)

  def json(conn, status \\ 200, body) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(body))
  end

  def problem(conn, status, code, extra \\ %{}) do
    conn
    |> put_resp_content_type("application/problem+json")
    |> send_resp(
      status,
      Jason.encode!(Map.merge(%{code: code, status: status, title: code, detail: "boom"}, extra))
    )
  end

  def body(conn) do
    {:ok, raw, _} = read_body(conn)
    if raw == "", do: nil, else: Jason.decode!(raw)
  end

  # Reports each request to the test process: {:req, method, path, body, headers}
  def report(conn, test_pid) do
    body = body(conn)

    send(
      test_pid,
      {:req, conn.method, conn.request_path, body, Map.new(conn.req_headers), conn.query_string}
    )

    {conn, body}
  end
end
