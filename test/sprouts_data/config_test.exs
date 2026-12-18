defmodule SproutsData.ConfigTest do
  # Changes application env, so it can't run alongside other tests.
  use ExUnit.Case, async: false

  setup do
    Application.put_env(:sprouts_data, :api_key, "sk_dsp_live_from_config")
    Application.put_env(:sprouts_data, :req_options, plug: {Req.Test, SproutsData.TestStub})

    on_exit(fn ->
      Application.delete_env(:sprouts_data, :api_key)
      Application.delete_env(:sprouts_data, :req_options)
    end)
  end

  test "application config reaches SproutsData.new/0 and Jido actions (as the testing guide says)" do
    pid = self()

    Req.Test.stub(SproutsData.TestStub, fn conn ->
      send(pid, {:key, Plug.Conn.get_req_header(conn, "x-api-key")})
      Req.Test.json(conn, %{"balance_usd" => "1.00"})
    end)

    assert {:ok, %{"balance_usd" => "1.00"}} = SproutsData.Credits.get(SproutsData.new())
    assert_received {:key, ["sk_dsp_live_from_config"]}

    assert {:ok, %{credits: %{"balance_usd" => "1.00"}}} =
             Jido.Exec.run(SproutsData.Jido.Actions.GetBalance, %{}, %{})

    assert_received {:key, ["sk_dsp_live_from_config"]}
  end

  test "explicit options override config" do
    assert SproutsData.new(api_key: "sk_dsp_live_explicit").api_key == "sk_dsp_live_explicit"
  end
end
