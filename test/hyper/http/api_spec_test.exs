defmodule Hyper.Http.ApiSpecTest do
  use ExUnit.Case, async: false

  import OpenApiSpex.TestAssertions, only: [assert_schema: 3]
  import Plug.Conn, only: [put_req_header: 3]
  import Plug.Test, only: [conn: 2, conn: 3, sent_resp: 1]

  alias Hyper.Http.Router

  @opts Router.init([])
  @api_spec Hyper.Http.ApiSpec.spec()

  @expected_routes [
    {:get, "/healthz"},
    {:get, "/readyz"},
    {:get, "/openapi"},
    {:get, "/v0/vms"},
    {:post, "/v0/vms"},
    {:get, "/v0/vms/{id}"},
    {:post, "/v0/vms/{vm_id}/fork"},
    {:post, "/v0/vms/{vm_id}/stop"},
    {:put, "/v0/vms/{vm_id}/set_firewall"},
    {:get, "/v0/vms/{vm_id}/usage"},
    {:post, "/v0/vms/{vm_id}/exec"}
  ]

  @valid_create_body %{
    "image" => "alpine",
    "instance_type" => "micro",
    "boot_args" => "console=ttyS0"
  }

  @firewall_body %{
    "firewall" => %{
      "inbound" => [%{"protocol" => "tcp", "ports" => [22, 22]}],
      "outbound" => false
    }
  }

  @response_cases [
    %{
      name: "healthz 200",
      method: :get,
      template: "/healthz",
      path: "/healthz",
      seam: :none,
      status: 200,
      schema: "StatusResponse"
    },
    %{
      name: "readyz 200",
      method: :get,
      template: "/readyz",
      path: "/readyz",
      seam: :ready_ok,
      status: 200,
      schema: "StatusResponse"
    },
    %{
      name: "readyz 503",
      method: :get,
      template: "/readyz",
      path: "/readyz",
      seam: :ready_error,
      status: 503,
      schema: "ErrorResponse"
    },
    %{
      name: "openapi 200",
      method: :get,
      template: "/openapi",
      path: "/openapi",
      seam: :none,
      status: 200,
      schema: "OpenApiDocumentResponse"
    },
    %{
      name: "list_vms 200",
      method: :get,
      template: "/v0/vms",
      path: "/v0/vms",
      query: [page_size: 2, page_token: "tok"],
      seam: :list_ok,
      status: 200,
      schema: "ListVmsResponse"
    },
    %{
      name: "list_vms 400",
      method: :get,
      template: "/v0/vms",
      path: "/v0/vms",
      query: [page_token: "bad-token"],
      seam: :list_bad_token,
      status: 400,
      schema: "ErrorResponse"
    },
    %{
      name: "create_vm 201",
      method: :post,
      template: "/v0/vms",
      path: "/v0/vms",
      body: @valid_create_body,
      seam: :create_ok,
      status: 201,
      schema: "CreateVmResponse"
    },
    %{
      name: "create_vm 400 missing fields",
      method: :post,
      template: "/v0/vms",
      path: "/v0/vms",
      body: %{"image" => "alpine"},
      seam: :none,
      status: 400,
      schema: "ErrorResponse"
    },
    %{
      name: "create_vm 503 machine unreachable",
      method: :post,
      template: "/v0/vms",
      path: "/v0/vms",
      body: @valid_create_body,
      seam: :create_unreachable,
      status: 503,
      schema: "ErrorResponse"
    },
    %{
      name: "create_vm 500 internal error",
      method: :post,
      template: "/v0/vms",
      path: "/v0/vms",
      body: @valid_create_body,
      seam: :create_error,
      status: 500,
      schema: "ErrorResponse"
    },
    %{
      name: "get_vm 200",
      method: :get,
      template: "/v0/vms/{id}",
      path: "/v0/vms/vm-1",
      seam: :get_found,
      status: 200,
      schema: "VmResponse"
    },
    %{
      name: "get_vm 404",
      method: :get,
      template: "/v0/vms/{id}",
      path: "/v0/vms/missing-vm",
      seam: :get_not_found,
      status: 404,
      schema: "ErrorResponse"
    },
    %{
      name: "fork_vm 200",
      method: :post,
      template: "/v0/vms/{vm_id}/fork",
      path: "/v0/vms/vm-1/fork",
      seam: :fork_ok,
      status: 200,
      schema: "VmResponse"
    },
    %{
      name: "fork_vm 500 machine unreachable",
      method: :post,
      template: "/v0/vms/{vm_id}/fork",
      path: "/v0/vms/vm-1/fork",
      seam: :fork_unreachable,
      status: 500,
      schema: "ErrorResponse"
    },
    %{
      name: "fork_vm 500 unhandled domain error",
      method: :post,
      template: "/v0/vms/{vm_id}/fork",
      path: "/v0/vms/vm-1/fork",
      seam: :fork_not_found,
      status: 500,
      schema: "ErrorResponse"
    },
    %{
      name: "stop_vm 200",
      method: :post,
      template: "/v0/vms/{vm_id}/stop",
      path: "/v0/vms/vm-1/stop",
      seam: :stop_ok,
      status: 200,
      schema: "StatusResponse"
    },
    %{
      name: "stop_vm 404",
      method: :post,
      template: "/v0/vms/{vm_id}/stop",
      path: "/v0/vms/vm-1/stop",
      seam: :stop_not_found,
      status: 404,
      schema: "ErrorResponse"
    },
    %{
      name: "stop_vm 500 unreachable",
      method: :post,
      template: "/v0/vms/{vm_id}/stop",
      path: "/v0/vms/vm-1/stop",
      seam: :stop_unreachable,
      status: 500,
      schema: "ErrorResponse"
    },
    %{
      name: "set_firewall 200",
      method: :put,
      template: "/v0/vms/{vm_id}/set_firewall",
      path: "/v0/vms/vm-1/set_firewall",
      body: @firewall_body,
      seam: :firewall_ok,
      status: 200,
      schema: "StatusResponse"
    },
    %{
      name: "set_firewall 400 missing firewall",
      method: :put,
      template: "/v0/vms/{vm_id}/set_firewall",
      path: "/v0/vms/vm-1/set_firewall",
      body: %{},
      seam: :none,
      status: 400,
      schema: "ErrorResponse"
    },
    %{
      name: "set_firewall 404",
      method: :put,
      template: "/v0/vms/{vm_id}/set_firewall",
      path: "/v0/vms/vm-1/set_firewall",
      body: @firewall_body,
      seam: :firewall_not_found,
      status: 404,
      schema: "ErrorResponse"
    },
    %{
      name: "set_firewall 500 unreachable",
      method: :put,
      template: "/v0/vms/{vm_id}/set_firewall",
      path: "/v0/vms/vm-1/set_firewall",
      body: @firewall_body,
      seam: :firewall_unreachable,
      status: 500,
      schema: "ErrorResponse"
    },
    %{
      name: "set_firewall 500 generic error",
      method: :put,
      template: "/v0/vms/{vm_id}/set_firewall",
      path: "/v0/vms/vm-1/set_firewall",
      body: @firewall_body,
      seam: :firewall_error,
      status: 500,
      schema: "ErrorResponse"
    },
    %{
      name: "usage 200",
      method: :get,
      template: "/v0/vms/{vm_id}/usage",
      path: "/v0/vms/vm-1/usage",
      seam: :usage_ok,
      status: 200,
      schema: "UsageResponse"
    },
    %{
      name: "usage 404",
      method: :get,
      template: "/v0/vms/{vm_id}/usage",
      path: "/v0/vms/missing-vm/usage",
      seam: :usage_not_found,
      status: 404,
      schema: "ErrorResponse"
    },
    %{
      name: "exec 200 stdout",
      method: :post,
      template: "/v0/vms/{vm_id}/exec",
      path: "/v0/vms/vm-1/exec",
      body: %{"argv" => ["echo", "hello"], "opts" => %{}},
      seam: :exec_stdout,
      status: 200,
      schema: "ExecResponse"
    },
    %{
      name: "exec 200 stderr",
      method: :post,
      template: "/v0/vms/{vm_id}/exec",
      path: "/v0/vms/vm-1/exec",
      body: %{"argv" => ["ls", "/nope"], "opts" => %{}},
      seam: :exec_stderr,
      status: 200,
      schema: "ExecResponse"
    },
    %{
      name: "exec 400 missing argv",
      method: :post,
      template: "/v0/vms/{vm_id}/exec",
      path: "/v0/vms/vm-1/exec",
      body: %{},
      seam: :none,
      status: 400,
      schema: "ErrorResponse"
    },
    %{
      name: "exec 503 error",
      method: :post,
      template: "/v0/vms/{vm_id}/exec",
      path: "/v0/vms/vm-1/exec",
      body: %{"argv" => ["echo", "hello"], "opts" => %{}},
      seam: :exec_error,
      status: 503,
      schema: "ErrorResponse"
    }
  ]

  setup do
    previous = Application.get_env(:hyper, Hyper.Http.Server)

    on_exit(fn ->
      case previous do
        nil -> Application.delete_env(:hyper, Hyper.Http.Server)
        config -> Application.put_env(:hyper, Hyper.Http.Server, config)
      end
    end)

    :ok
  end

  test "GET /openapi serves a valid JSON spec containing every documented route" do
    conn =
      :get
      |> conn("/openapi")
      |> Router.call(@opts)

    assert conn.status == 200
    assert ["application/json" <> _] = Plug.Conn.get_resp_header(conn, "content-type")

    body = Jason.decode!(conn.resp_body)

    expected_paths = @expected_routes |> Enum.map(fn {_method, path} -> path end) |> Enum.uniq()
    assert Enum.sort(Map.keys(body["paths"])) == Enum.sort(expected_paths)
    assert Enum.sort(Map.keys(@api_spec.paths)) == Enum.sort(expected_paths)

    for {method, path} <- @expected_routes do
      assert is_map(body["paths"][path][to_string(method)])
    end

    assert_schema(body, "OpenApiDocumentResponse", @api_spec)
  end

  test "every documented response has a matching schema case and every case is documented" do
    documented =
      for {path, item} <- @api_spec.paths,
          method <- [:get, :put, :post, :delete, :patch, :options, :head, :trace],
          operation = Map.get(item, method),
          operation != nil,
          status <- Map.keys(operation.responses) do
        {method, path, status}
      end

    assert Enum.sort(documented_routes(documented)) == Enum.sort(@expected_routes)

    covered = Enum.map(@response_cases, fn c -> {c.method, c.template, c.status} end)

    assert MapSet.new(covered) == MapSet.new(documented)
  end

  for c <- @response_cases do
    test "#{c.name} matches #{c.schema}" do
      Application.put_env(:hyper, Hyper.Http.Server, seams_for(unquote(c.seam)))

      {status, resp_body} = call_route(unquote(Macro.escape(c)))
      assert status == unquote(c.status)

      body = Jason.decode!(resp_body)
      assert_schema(body, unquote(c.schema), @api_spec)
    end
  end

  defp documented_routes(documented) do
    documented
    |> Enum.map(fn {method, path, _status} -> {method, path} end)
    |> Enum.uniq()
  end

  defp call_route(%{method: method, path: path} = c) do
    url =
      case c[:query] do
        nil -> path
        query -> path <> "?" <> URI.encode_query(query)
      end

    req =
      case c[:body] do
        nil ->
          conn(method, url)

        body ->
          conn(method, url, Jason.encode!(body))
          |> put_req_header("content-type", "application/json")
      end

    result =
      try do
        {:ok, Router.call(req, @opts)}
      rescue
        _ -> :raised_after_handle_errors
      end

    case result do
      {:ok, conn} ->
        {conn.status, conn.resp_body}

      :raised_after_handle_errors ->
        # Plug.ErrorHandler sends handle_errors/2's response before re-raising.
        {status, _headers, body} = sent_resp(req)
        {status, body}
    end
  end

  defp seams_for(id) do
    Map.fetch!(
      %{
        none: [],
        ready_ok: [ready: fn -> {:ok, %{}} end],
        ready_error: [ready: fn -> {:error, :down} end],
        list_ok: [list_vms: fn _, _ -> {:ok, [%{vm_id: "vm-1"}], "next"} end],
        list_bad_token: [list_vms: fn _, _ -> {:error, "bad-token"} end],
        create_ok: [
          create_vm: fn _ -> {:created, "vm-1", "node-a@127.0.0.1", "2041:0:140F::875b:131b"} end
        ],
        create_unreachable: [create_vm: fn _ -> {:error, :machine_unreachable} end],
        create_error: [create_vm: fn _ -> {:error, :unexpected_failure} end],
        get_found: [get_vm: fn "vm-1" -> {:found, "node-a@127.0.0.1"} end],
        get_not_found: [get_vm: fn _ -> :not_found end],
        fork_ok: [fork_vm: fn "vm-1" -> {:forked, "vm-child"} end],
        fork_unreachable: [fork_vm: fn _ -> {:error, :machine_unreachable} end],
        fork_not_found: [fork_vm: fn _ -> {:error, :not_found} end],
        stop_ok: [stop_vm: fn _ -> :ok end],
        stop_not_found: [stop_vm: fn _ -> {:error, :not_found} end],
        stop_unreachable: [stop_vm: fn _ -> {:error, :unreachable} end],
        firewall_ok: [set_firewall: fn _, _ -> :ok end],
        firewall_not_found: [set_firewall: fn _, _ -> {:error, :not_found} end],
        firewall_unreachable: [set_firewall: fn _, _ -> {:error, :unreachable} end],
        firewall_error: [set_firewall: fn _, _ -> {:error, :runtime_error} end],
        usage_ok: [get_vm_usage: fn _ -> {:ok, 10_023} end],
        usage_not_found: [get_vm_usage: fn _ -> :not_found end],
        exec_stdout: [exec_vm: fn _, _, _ -> {:stdout, "hello\n", 0} end],
        exec_stderr: [exec_vm: fn _, _, _ -> {:stderr, "not found\n", 1} end],
        exec_error: [exec_vm: fn _, _, _ -> {:error, :node_unreachable} end]
      },
      id
    )
  end
end
