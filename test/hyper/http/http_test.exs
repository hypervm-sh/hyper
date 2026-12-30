defmodule Hyper.HttpTest do
  use ExUnit.Case, async: true

  test "logs the enabled HTTP endpoint with its configured address" do
    previous = Application.get_env(:hyper, Hyper.Cfg.Http)

    on_exit(fn -> Application.put_env(:hyper, Hyper.Cfg.Http, previous) end)

    Application.put_env(:hyper, Hyper.Cfg.Http,
      enabled: true,
      port: 8080,
      http_server_opts: [ip: {0, 0, 0, 0}]
    )

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert [{Plug.Cowboy, _opts}] = Hyper.Http.server_children()
      end)

    assert log =~ "Running Hyper.Http.Router with Cowboy using http://0.0.0.0:8080"
  end
end
