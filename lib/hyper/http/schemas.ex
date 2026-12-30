defmodule Hyper.Http.Schemas do
  @moduledoc """
  OpenAPI schema definitions for the HTTP API request and response bodies.
  """

  defmodule StatusResponse do
    @moduledoc "Generic `{status: string}` response body."
    alias OpenApiSpex.Schema
    require OpenApiSpex

    @spec schema() :: OpenApiSpex.Schema.t()
    OpenApiSpex.schema(
      %{
        title: "StatusResponse",
        type: :object,
        required: [:status],
        properties: %{
          status: %Schema{type: :string}
        }
      },
      struct?: false
    )
  end

  defmodule ErrorResponse do
    @moduledoc "Error response body with nested `error.code` and `error.message`."
    alias OpenApiSpex.Schema
    require OpenApiSpex

    @spec schema() :: OpenApiSpex.Schema.t()
    OpenApiSpex.schema(
      %{
        title: "ErrorResponse",
        type: :object,
        required: [:error],
        properties: %{
          error: %Schema{
            type: :object,
            required: [:code, :message],
            properties: %{
              code: %Schema{type: :string},
              message: %Schema{type: :string}
            }
          }
        }
      },
      struct?: false
    )
  end

  defmodule OpenApiDocumentResponse do
    @moduledoc "OpenAPI document served by `GET /openapi`."
    alias OpenApiSpex.Schema
    require OpenApiSpex

    @spec schema() :: OpenApiSpex.Schema.t()
    OpenApiSpex.schema(
      %{
        title: "OpenApiDocumentResponse",
        type: :object,
        required: [:openapi, :info, :paths],
        properties: %{
          openapi: %Schema{type: :string},
          info: %Schema{
            type: :object,
            required: [:title, :version],
            properties: %{
              title: %Schema{type: :string},
              version: %Schema{type: :string}
            }
          },
          paths: %Schema{type: :object}
        }
      },
      struct?: false
    )
  end

  defmodule ListVmsResponse do
    @moduledoc "Paginated VM list response body."
    alias OpenApiSpex.Schema
    require OpenApiSpex

    @spec schema() :: OpenApiSpex.Schema.t()
    OpenApiSpex.schema(
      %{
        title: "ListVmsResponse",
        type: :object,
        required: [:vms, :next_page_token],
        properties: %{
          vms: %Schema{
            type: :array,
            items: %Schema{
              type: :object,
              required: [:vm_id],
              properties: %{
                vm_id: %Schema{type: :string}
              }
            }
          },
          next_page_token: %Schema{type: :string}
        }
      },
      struct?: false
    )
  end

  defmodule CreateVmRequest do
    @moduledoc "Request body for `POST /v0/vms`."
    alias OpenApiSpex.Schema
    require OpenApiSpex

    @spec schema() :: OpenApiSpex.Schema.t()
    OpenApiSpex.schema(
      %{
        title: "CreateVmRequest",
        type: :object,
        required: [:image, :instance_type, :boot_args],
        properties: %{
          image: %Schema{type: :string},
          instance_type: %Schema{
            type: :string,
            description:
              "Instance size name (micro, milli, centi, deci, base, deca, hecto, kilo, mega, giga, tera)"
          },
          boot_args: %Schema{type: :string},
          architecture: %Schema{type: :string},
          label: %Schema{type: :string}
        }
      },
      struct?: false
    )
  end

  defmodule CreateVmResponse do
    @moduledoc "Response body for a created VM."
    alias OpenApiSpex.Schema
    require OpenApiSpex

    @spec schema() :: OpenApiSpex.Schema.t()
    OpenApiSpex.schema(
      %{
        title: "CreateVmResponse",
        type: :object,
        required: [:status, :vm_id, :ip_address],
        properties: %{
          status: %Schema{type: :string},
          vm_id: %Schema{type: :string},
          ip_address: %Schema{type: :string}
        }
      },
      struct?: false
    )
  end

  defmodule VmResponse do
    @moduledoc "Response body carrying a VM identifier and status (`get_vm` / `fork_vm`)."
    alias OpenApiSpex.Schema
    require OpenApiSpex

    @spec schema() :: OpenApiSpex.Schema.t()
    OpenApiSpex.schema(
      %{
        title: "VmResponse",
        type: :object,
        required: [:status, :vm],
        properties: %{
          status: %Schema{type: :string},
          vm: %Schema{type: :string}
        }
      },
      struct?: false
    )
  end

  defmodule SetFirewallRequest do
    @moduledoc "Request body for `PUT /v0/vms/:vm_id/set_firewall`."
    alias OpenApiSpex.Schema
    require OpenApiSpex

    @spec schema() :: OpenApiSpex.Schema.t()
    OpenApiSpex.schema(
      %{
        title: "SetFirewallRequest",
        type: :object,
        required: [:firewall],
        properties: %{
          firewall: %Schema{
            type: :object,
            required: [:inbound, :outbound],
            properties: %{
              inbound: %Schema{
                type: :array,
                items: %Schema{
                  type: :object,
                  required: [:protocol, :ports],
                  properties: %{
                    protocol: %Schema{type: :string, enum: ["tcp", "udp"]},
                    ports: %Schema{
                      type: :array,
                      items: %Schema{type: :integer}
                    }
                  }
                }
              },
              outbound: %Schema{type: :boolean}
            }
          }
        }
      },
      struct?: false
    )
  end

  defmodule UsageResponse do
    @moduledoc "Response body for VM CPU usage."
    alias OpenApiSpex.Schema
    require OpenApiSpex

    @spec schema() :: OpenApiSpex.Schema.t()
    OpenApiSpex.schema(
      %{
        title: "UsageResponse",
        type: :object,
        required: [:vm_usage],
        properties: %{
          vm_usage: %Schema{type: :integer, description: "VM usage in microseconds"}
        }
      },
      struct?: false
    )
  end

  defmodule ExecRequest do
    @moduledoc "Request body for `POST /v0/vms/:vm_id/exec`."
    alias OpenApiSpex.Schema
    require OpenApiSpex

    @spec schema() :: OpenApiSpex.Schema.t()
    OpenApiSpex.schema(
      %{
        title: "ExecRequest",
        type: :object,
        required: [:argv],
        properties: %{
          argv: %Schema{
            type: :array,
            items: %Schema{type: :string}
          },
          opts: %Schema{type: :object}
        }
      },
      struct?: false
    )
  end

  defmodule ExecResponse do
    @moduledoc "Response body for VM exec stdout/stderr results."
    alias OpenApiSpex.Schema
    require OpenApiSpex

    @spec schema() :: OpenApiSpex.Schema.t()
    OpenApiSpex.schema(
      %{
        title: "ExecResponse",
        type: :object,
        required: [:status, :output, :exit_code],
        properties: %{
          status: %Schema{type: :string},
          output: %Schema{type: :string},
          exit_code: %Schema{type: :integer}
        }
      },
      struct?: false
    )
  end
end
