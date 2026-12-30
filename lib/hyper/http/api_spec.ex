defmodule Hyper.Http.ApiSpec do
  @moduledoc """
  Hand-written OpenAPI 3 specification for `Hyper.Http.Router`.
  """

  alias Hyper.Http.Schemas
  alias OpenApiSpex.Info
  alias OpenApiSpex.MediaType
  alias OpenApiSpex.OpenApi
  alias OpenApiSpex.Operation
  alias OpenApiSpex.Parameter
  alias OpenApiSpex.PathItem
  alias OpenApiSpex.RequestBody
  alias OpenApiSpex.Response
  alias OpenApiSpex.Schema
  alias OpenApiSpex.Server

  @behaviour OpenApiSpex.OpenApi

  @typep json_content_map :: %{<<_::128>> => %MediaType{schema: module()}}

  @doc "Builds the OpenAPI specification for Hyper's HTTP routes."
  @impl OpenApiSpex.OpenApi
  @spec spec() :: OpenApiSpex.OpenApi.t()
  def spec do
    %OpenApi{
      info: %Info{title: "Hyper API", version: "0.1.0"},
      servers: [%Server{url: "http://127.0.0.1:8081"}],
      paths: paths()
    }
    |> OpenApiSpex.resolve_schema_modules()
  end

  @spec paths() :: OpenApiSpex.Paths.t()
  defp paths do
    vm_id_params = [path_param(:vm_id)]

    %{
      "/healthz" => %PathItem{
        get: %Operation{
          operationId: "getHealthz",
          summary: "Liveness probe",
          tags: ["health"],
          responses: %{200 => json_response("System is live", Schemas.StatusResponse)}
        }
      },
      "/readyz" => %PathItem{
        get: %Operation{
          operationId: "getReadyz",
          summary: "Readiness probe",
          tags: ["health"],
          responses: %{
            200 => json_response("System DB and Cluster are ready", Schemas.StatusResponse),
            503 => json_response("System DB or Cluster is not ready", Schemas.ErrorResponse)
          }
        }
      },
      "/openapi" => %PathItem{
        get: %Operation{
          operationId: "getOpenApi",
          summary: "OpenAPI specification document",
          tags: ["openapi"],
          responses: %{
            200 => json_response("OpenAPI 3 JSON document", Schemas.OpenApiDocumentResponse)
          }
        }
      },
      "/v0/vms" => %PathItem{
        get: %Operation{
          operationId: "listVms",
          summary: "List VMs",
          tags: ["vms"],
          parameters: [
            query_param(:page_size, :integer),
            query_param(:page_token, :string)
          ],
          responses: %{
            200 => json_response("Page of VMs", Schemas.ListVmsResponse),
            400 => json_response("Bad page token", Schemas.ErrorResponse)
          }
        },
        post: %Operation{
          operationId: "createVm",
          summary: "Create a VM",
          tags: ["vms"],
          requestBody: json_body(Schemas.CreateVmRequest),
          responses: %{
            201 => json_response("VM created", Schemas.CreateVmResponse),
            400 => json_response("Missing required fields", Schemas.ErrorResponse),
            500 => json_response("Internal server error", Schemas.ErrorResponse),
            503 => json_response("Machine unreachable", Schemas.ErrorResponse)
          }
        }
      },
      "/v0/vms/{id}" => %PathItem{
        get: %Operation{
          operationId: "getVm",
          summary: "Get a VM by id",
          tags: ["vms"],
          parameters: [path_param(:id)],
          responses: %{
            200 => json_response("VM found", Schemas.VmResponse),
            404 => json_response("VM not found", Schemas.ErrorResponse)
          }
        }
      },
      "/v0/vms/{vm_id}/fork" => %PathItem{
        post: %Operation{
          operationId: "forkVm",
          summary: "Fork a VM",
          tags: ["vms"],
          parameters: vm_id_params,
          responses: %{
            200 => json_response("VM forked", Schemas.VmResponse),
            500 => json_response("Machine unreachable or internal error", Schemas.ErrorResponse)
          }
        }
      },
      "/v0/vms/{vm_id}/stop" => %PathItem{
        post: %Operation{
          operationId: "stopVm",
          summary: "Stop a VM",
          tags: ["vms"],
          parameters: vm_id_params,
          responses: %{
            200 => json_response("VM stopped", Schemas.StatusResponse),
            404 => json_response("VM not found", Schemas.ErrorResponse),
            500 => json_response("Machine unreachable", Schemas.ErrorResponse)
          }
        }
      },
      "/v0/vms/{vm_id}/set_firewall" => %PathItem{
        put: %Operation{
          operationId: "setVmFirewall",
          summary: "Set VM firewall rules",
          tags: ["vms"],
          parameters: vm_id_params,
          requestBody: json_body(Schemas.SetFirewallRequest),
          responses: %{
            200 => json_response("Firewall set", Schemas.StatusResponse),
            400 => json_response("Missing firewall field", Schemas.ErrorResponse),
            404 => json_response("VM not found", Schemas.ErrorResponse),
            500 => json_response("Failed to set firewall", Schemas.ErrorResponse)
          }
        }
      },
      "/v0/vms/{vm_id}/usage" => %PathItem{
        get: %Operation{
          operationId: "getVmUsage",
          summary: "Get VM CPU usage",
          tags: ["vms"],
          parameters: vm_id_params,
          responses: %{
            200 => json_response("VM usage", Schemas.UsageResponse),
            404 => json_response("VM not found", Schemas.ErrorResponse)
          }
        }
      },
      "/v0/vms/{vm_id}/exec" => %PathItem{
        post: %Operation{
          operationId: "execVm",
          summary: "Execute a command inside a VM",
          tags: ["vms"],
          parameters: vm_id_params,
          requestBody: json_body(Schemas.ExecRequest),
          responses: %{
            200 => json_response("Command output (stdout or stderr)", Schemas.ExecResponse),
            400 => json_response("Missing argv field", Schemas.ErrorResponse),
            503 => json_response("Exec request failed", Schemas.ErrorResponse)
          }
        }
      }
    }
  end

  @spec path_param(atom()) :: Parameter.t()
  defp path_param(name) do
    %Parameter{name: name, in: :path, required: true, schema: %Schema{type: :string}}
  end

  @spec query_param(atom(), atom()) :: Parameter.t()
  defp query_param(name, type) do
    %Parameter{name: name, in: :query, required: false, schema: %Schema{type: type}}
  end

  @spec json_body(module()) :: RequestBody.t()
  defp json_body(schema_module) do
    %RequestBody{required: true, content: json_content(schema_module)}
  end

  @spec json_response(String.t(), module()) :: Response.t()
  defp json_response(description, schema_module) do
    %Response{description: description, content: json_content(schema_module)}
  end

  @spec json_content(module()) :: json_content_map()
  defp json_content(schema_module) do
    %{"application/json" => %MediaType{schema: schema_module}}
  end
end
