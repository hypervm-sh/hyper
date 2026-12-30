defmodule Hyper.Http.Router do
  use Plug.Router
  use Plug.ErrorHandler

  require Logger
  alias Hyper.Http.Handlers
  alias Hyper.Http.Plugs.VerifyRequest

  import Hyper.Http.Api, only: [error: 2]

  plug(OpenApiSpex.Plug.PutApiSpec, module: Hyper.Http.ApiSpec)

  plug(:match)

  plug(Plug.Parsers,
    parsers: [:json],
    pass: ["application/json"],
    json_decoder: Jason
  )

  plug(VerifyRequest,
    required_fields: %{
      {"PUT", "/v0/vms/:/set_firewall"} => ["firewall"],
      {"POST", "/v0/vms/:vm_id/exec"} => ["argv"],
      {"POST", "/v0/vms"} => ["image", "instance_type", "boot_args"]
    }
  )

  plug(:dispatch)

  get "/healthz" do
    respond(conn, Handlers.Health.live())
  end

  get "/readyz" do
    respond(conn, Handlers.Health.ready())
  end

  get "/v0/vms" do
    params = conn.query_params
    respond(conn, Handlers.Vms.list_vms(params))
  end

  post "/v0/vms" do
    %Plug.Conn{body_params: payload} = conn
    respond(conn, Handlers.Vms.create_vm(payload))
  end

  get "/v0/vms/:id" do
    respond(conn, Handlers.Vms.get_vm(id))
  end

  post "/v0/vms/:vm_id/fork" do
    respond(conn, Handlers.Vms.fork_vm(vm_id))
  end

  post "/v0/vms/:vm_id/stop" do
    respond(conn, Handlers.Vms.stop_vm(vm_id))
  end

  put "/v0/vms/:vm_id/set_firewall" do
    get_firewall = Map.get(conn.body_params, "firewall")
    respond(conn, Handlers.Vms.set_firewall(vm_id, get_firewall))
  end

  get "/v0/vms/:vm_id/usage" do
    respond(conn, Handlers.Vms.usage(vm_id))
  end

  post "/v0/vms/:vm_id/exec" do
    get_argv = Map.get(conn.body_params, "argv")
    get_opts = Map.get(conn.body_params, "opts")

    respond(conn, Handlers.Vms.exec(vm_id, get_argv, get_opts))
  end

  get "/openapi" do
    OpenApiSpex.Plug.RenderSpec.call(conn, OpenApiSpex.Plug.RenderSpec.init([]))
  end

  match _ do
    respond(conn, {404, error("Not Found", "endpoint not found")})
  end

  defp respond(conn, {status_code, body}) when is_integer(status_code),
    do: Hyper.Http.Api.send_json_response(conn, status_code, body)

  @impl Plug.ErrorHandler
  def handle_errors(%Plug.Conn{state: :sent} = conn, _meta), do: conn

  def handle_errors(
        conn,
        %{
          kind: :error,
          reason:
            %VerifyRequest.IncompleteRequestError{
              message: msg
            } = _reason
        }
      ) do
    respond(conn, {400, error("Bad Request", msg)})
  end

  def handle_errors(conn, %{kind: :error, reason: %Plug.Parsers.ParseError{} = error}) do
    respond(conn, {400, error("Bad Request", Exception.message(error))})
  end

  def handle_errors(conn, %{kind: :error, reason: %Plug.Conn.InvalidQueryError{} = error}) do
    respond(conn, {400, error("Bad Request", Exception.message(error))})
  end

  def handle_errors(conn, %{kind: kind, reason: reason, stack: stack}) do
    Logger.error(Exception.format(kind, reason, stack))
    respond(conn, {500, error("internal server error", error_reason_message(reason))})
  end

  defp error_reason_message(reason) when is_exception(reason), do: Exception.message(reason)
  defp error_reason_message(reason), do: inspect(reason)
end
