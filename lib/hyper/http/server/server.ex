defmodule Hyper.Http.Server do
  @moduledoc """
   Server which contains logic which route handlers use
  """
  use OpenTelemetryDecorator
  require Logger

  def ready do
    result =
      case Application.get_env(:hyper, __MODULE__, [])[:ready] do
        fun when is_function(fun, 0) -> fun.()
        _ -> Hyper.Health.ready()
      end

    case result do
      {:ok, _} -> :ok
      {:error, _} -> :error
    end
  end

  @decorate with_span("Hyper.Http.Server.list_vms", include: [:page_size])
  def list_vms(page_size, page_token \\ "") do
    case Application.get_env(:hyper, __MODULE__, [])[:list_vms] do
      fun when is_function(fun, 2) -> fun.(page_size, page_token)
      _ -> _list_vms(page_size, page_token)
    end
  end

  defp _list_vms(page_size, page_token) do
    case Hyper.Page.paginate(
           Hyper.Cluster.Routing.all(),
           page_size,
           page_token,
           Hyper.Pageable.Vm
         ) do
      {:ok, {page, next}} ->
        {:ok,
         Enum.map(
           page,
           fn {vm_id, _node} -> %{vm_id: vm_id} end
         ), next}

      {:error, bad_page_token} ->
        {:error, bad_page_token}
    end
  end

  @decorate with_span("Hyper.Http.Server.create_vm")
  def create_vm(payload) do
    case Application.get_env(:hyper, __MODULE__, [])[:create_vm] do
      fun when is_function(fun, 1) -> fun.(payload)
      _ -> _create_vm(payload)
    end
  end

  @spec _create_vm(map()) :: {:created, String.t(), node(), String.t()} | {:error, term()}
  def _create_vm(payload) do
    %{
      "image" => image_ref,
      "boot_args" => boot_args,
      "instance_type" => type
    } = payload

    arch = Map.get(payload, "architecture", nil)
    label = Map.get(payload, "label")

    with {:ok, type} <- instance_type(type),
         {:ok, arch} <- instance_arch(arch),
         {:ok, load_opts} <- load_opts(label),
         {:ok, img_id} <- Hyper.Img.OciLoader.load(image_ref, load_opts),
         spec = %Hyper.Vm.Spec{
           img_id: img_id,
           type: type,
           arch: arch,
           boot_args: boot_args
         },
         {:ok, pid} <- Hyper.create_vm(spec),
         vm_id when is_binary(vm_id) <- Hyper.id(pid),
         {:ok, ipv6} <- Hyper.address(pid) do
      {:created, vm_id, node(pid), to_string(:inet.ntoa(ipv6))}
    else
      nil -> {:error, :machine_unreachable}
      {:error, reason} -> {:error, reason}
    end
  end

  defp instance_type(type) when is_atom(type) do
    if type in Hyper.Vm.Instance.types(), do: {:ok, type}, else: {:error, :bad_instance_type}
  end

  defp instance_type(type) when is_binary(type) do
    case Enum.find(Hyper.Vm.Instance.types(), &(Atom.to_string(&1) == type)) do
      nil -> {:error, :bad_instance_type}
      found -> {:ok, found}
    end
  end

  defp instance_type(_type), do: {:error, :bad_instance_type}

  defp instance_arch(nil), do: {:ok, nil}

  defp instance_arch(arch) when is_atom(arch) do
    if arch in Hyper.Vm.Instance.arches(), do: {:ok, arch}, else: {:error, :bad_arch}
  end

  defp instance_arch(arch) when is_binary(arch) do
    case Enum.find(Hyper.Vm.Instance.arches(), &(Atom.to_string(&1) == arch)) do
      nil -> {:error, :bad_arch}
      found -> {:ok, found}
    end
  end

  defp instance_arch(_arch), do: {:error, :bad_arch}

  defp load_opts(label) when label in [nil, ""], do: {:ok, []}

  defp load_opts(label) when is_binary(label) do
    if Hyper.Img.Db.Repo.storable_text?(label),
      do: {:ok, [label: label]},
      else: {:error, :bad_label}
  end

  defp load_opts(_label), do: {:error, :bad_label}

  @decorate with_span("Hyper.Http.Server.get_vm", include: [:id])
  def get_vm(id) do
    case Application.get_env(:hyper, __MODULE__, [])[:get_vm] do
      fun when is_function(fun, 1) ->
        fun.(id)

      _ ->
        case Hyper.whereis(id) do
          nil -> :not_found
          node -> {:found, to_string(node)}
        end
    end
  end

  @decorate with_span("Hyper.Http.Server.get_vm_usage", include: [:id])
  def get_vm_usage(id) do
    case Application.get_env(:hyper, __MODULE__, [])[:get_vm_usage] do
      fun when is_function(fun, 1) ->
        fun.(id)

      _ ->
        case Hyper.usage(id) do
          {:error, :not_found} -> :not_found
          {:ok, vm_usage} -> {:ok, Unit.Time.as_us(vm_usage)}
        end
    end
  end

  @decorate with_span("Hyper.Http.Server.fork_vm", include: [:vm_id])
  def fork_vm(vm_id) do
    case Application.get_env(:hyper, __MODULE__, [])[:fork_vm] do
      fun when is_function(fun, 1) ->
        fun.(vm_id)

      _ ->
        case Hyper.fork_vm(vm_id) do
          {:ok, vm} ->
            id = Hyper.id(vm)

            if id == nil do
              {:error, :machine_unreachable}
            else
              {:forked, id}
            end

          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  @decorate with_span("Hyper.Http.Server.stop_vm", include: [:vm_id])
  def stop_vm(vm_id) do
    case Application.get_env(:hyper, __MODULE__, [])[:stop_vm] do
      fun when is_function(fun, 1) ->
        fun.(vm_id)

      _ ->
        case Hyper.stop_vm(vm_id) do
          :ok ->
            :ok

          {:error, :not_found} ->
            {:error, :not_found}

          {:error, reason} when reason in [:unreachable, :machine_unreachable] ->
            {:error, :unreachable}

          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  @decorate with_span("Hyper.Http.Server.set_firewall", include: [:vm_id])
  def set_firewall(vm_id, get_firewall) do
    case Application.get_env(:hyper, __MODULE__, [])[:set_firewall] do
      fun when is_function(fun, 2) ->
        fun.(vm_id, get_firewall)

      _ ->
        _set_firewall(vm_id, get_firewall)
    end
  end

  @spec _set_firewall(String.t(), map()) :: :ok | {:error, term()}
  def _set_firewall(vm_id, get_firewall) do
    fw = Map.get(get_firewall || %{}, "firewall") || get_firewall || %{}
    inbound = Map.get(fw, "inbound") || []
    outbound = Map.get(fw, "outbound", false)

    with {:ok, inbound_rules} <- port_rules(inbound),
         {:ok, outbound_blocked} <- outbound_blocked_rules(outbound),
         {:ok, firewall} <- Hyper.Vm.Firewall.new(inbound_rules, outbound_blocked) do
      case Hyper.set_vm_firewall(vm_id, firewall) do
        :ok ->
          :ok

        {:error, :not_found} ->
          {:error, :not_found}

        {:error, reason} when reason in [:unreachable, :machine_unreachable] ->
          {:error, :unreachable}

        {:error, reason} ->
          {:error, reason}
      end
    else
      {:error, reason} -> {:error, {:invalid_firewall, reason}}
    end
  rescue
    e ->
      Logger.error("Failed to set firewall: #{Exception.message(e)}")
      {:error, :runtime_error}
  end

  defp port_rules(rules) when is_list(rules) do
    Enum.reduce_while(rules, {:ok, []}, fn rule, {:ok, acc} ->
      case port_rule(rule) do
        {:ok, parsed} -> {:cont, {:ok, [parsed | acc]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, reversed} -> {:ok, Enum.reverse(reversed)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp port_rules(_rules), do: {:error, :bad_firewall_rules}

  defp port_rule(%{} = rule) do
    proto = Map.get(rule, "protocol", Map.get(rule, :protocol))
    ports = Map.get(rule, "ports", Map.get(rule, :ports))

    with {:ok, proto_atom} <- protocol(proto),
         {:ok, range} <- port_range(ports) do
      {:ok, {proto_atom, range}}
    end
  end

  defp port_rule(rule), do: {:error, {:bad_firewall_rule, rule}}

  defp protocol(p) when p in [:tcp, "tcp"], do: {:ok, :tcp}
  defp protocol(p) when p in [:udp, "udp"], do: {:ok, :udp}
  defp protocol(p), do: {:error, {:bad_protocol, p}}

  defp port_range([p]) when is_integer(p), do: {:ok, Range.new(p, p, 1)}

  defp port_range([first | _] = ports) when is_integer(first) do
    last = List.last(ports)

    if is_integer(last) and last >= first do
      {:ok, Range.new(first, last, 1)}
    else
      {:error, :bad_ports}
    end
  end

  defp port_range(_ports), do: {:error, :bad_ports}

  defp outbound_blocked_rules(flag) when flag in [false, nil], do: {:ok, []}

  defp outbound_blocked_rules(true),
    do: {:ok, [{:tcp, Range.new(1, 65_535, 1)}, {:udp, Range.new(1, 65_535, 1)}]}

  defp outbound_blocked_rules(rules) when is_list(rules), do: port_rules(rules)
  defp outbound_blocked_rules(_other), do: {:error, :bad_outbound}

  @decorate with_span("Hyper.Http.Server.exec_vm", include: [:id])
  def exec_vm(id, argv, opts) do
    case Application.get_env(:hyper, __MODULE__, [])[:exec_vm] do
      fun when is_function(fun, 3) -> fun.(id, argv, opts)
      _ -> _exec_vm(id, argv, opts)
    end
  end

  @spec _exec_vm(String.t(), [String.t()], map() | keyword() | nil) ::
          {:stdout, String.t(), integer()}
          | {:stderr, String.t(), integer()}
          | {:error, term()}
  def _exec_vm(id, argv, opts) do
    case Hyper.exec(id, argv, exec_opts(opts)) do
      {:ok, %{stdout: stdout, stderr: stderr, exit_code: code}} ->
        if stdout == "" and stderr != "" do
          {:stderr, stderr, code}
        else
          {:stdout, stdout, code}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp exec_opts(nil), do: []
  defp exec_opts(opts) when is_list(opts), do: opts

  defp exec_opts(opts) when is_map(opts) do
    env = Map.get(opts, "env")
    cwd = Map.get(opts, "cwd")
    timeout_ms = Map.get(opts, "timeout_ms", Map.get(opts, "timeout"))

    base = [env: if(is_map(env), do: env, else: %{}), cwd: if(is_binary(cwd), do: cwd, else: nil)]

    if is_integer(timeout_ms), do: base ++ [timeout: timeout_ms], else: base
  end

  defp exec_opts(_opts), do: []
end
