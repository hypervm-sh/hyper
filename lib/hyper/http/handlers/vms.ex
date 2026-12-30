defmodule Hyper.Http.Handlers.Vms do
  @moduledoc """
    Handlers for Vm routes. Returns `{status, body}`
  """

  # Handlers are not suppose to touch conn

  import Hyper.Http.Api, only: [error: 2]

  @type result :: {pos_integer(), map()}

  def list_vms(params) do
    page_size =
      case Map.get(params, "page_size", "10") |> Integer.parse() do
        {size, ""} -> size
        _ -> 0
      end

    page_token = Map.get(params, "page_token", "")

    case Hyper.Http.Server.list_vms(page_size, page_token) do
      {:ok, vm_ids, next_token} ->
        {200, %{vms: vm_ids, next_page_token: next_token}}

      {:error, bad_page_token} ->
        {400, error("Unavailable VMs", "Could not fetch VMs. Bad page token #{bad_page_token}")}
    end
  end

  def create_vm(payload) do
    case Hyper.Http.Server.create_vm(payload) do
      {:created, vm_id, _node_id, ipv6} ->
        {201,
         %{
           status: "created",
           vm_id: vm_id,
           ip_address: ipv6
         }}

      {:error, :machine_unreachable} ->
        {503, error("Machine Unreachable", "The Machine for VM creation is unreachable")}

      {:error, :bad_instance_type} ->
        {400, error("Bad Request", "instance_type must be a valid instance size name")}

      {:error, :bad_arch} ->
        {400, error("Bad Request", "architecture must be x86_64 or aarch64")}

      {:error, :bad_label} ->
        {400, error("Bad Request", "label is not a valid image label")}

      {:error, reason} ->
        {500, error("Internal Server Error", "Could not create VM: #{inspect(reason)}")}
    end
  end

  def get_vm(id) do
    case Hyper.Http.Server.get_vm(id) do
      :not_found -> {404, error("Not Found", "Machine with id #{id} not found")}
      {:found, vm} -> {200, %{status: "Found", vm: vm}}
    end
  end

  def fork_vm(id) do
    case Hyper.Http.Server.fork_vm(id) do
      {:forked, vm} ->
        {200, %{status: "Forked", vm: vm}}

      {:error, :machine_unreachable} ->
        {500, error("Machine Unreachable", "The Machine for VM forking is unreachable")}
    end
  end

  def stop_vm(id) do
    case Hyper.Http.Server.stop_vm(id) do
      :ok ->
        {200, %{status: "Machine stopped"}}

      {:error, :not_found} ->
        {404, error("Not Found", "Machine with #{id} not found")}

      {:error, :unreachable} ->
        {500, error("Machine Unreachable", "Machine with #{id} for VM forking is unreachable")}

      {:error, reason} ->
        {500, error("Internal Server Error", "Could not stop VM #{id}: #{inspect(reason)}")}
    end
  end

  def set_firewall(id, get_firewall) do
    case Hyper.Http.Server.set_firewall(id, get_firewall) do
      :ok ->
        {200, %{status: "Firewall set"}}

      {:error, :not_found} ->
        {404, error("Not Found", "Machine with #{id} not found")}

      {:error, :unreachable} ->
        {500,
         error("Machine Unreachable", "Machine with #{id} for setting firewall  is unreachable")}

      {:error, {:invalid_firewall, reason}} ->
        {400, error("Bad Request", "Invalid firewall rules: #{inspect(reason)}")}

      {:error, _} ->
        {500, error("Internal Server Error", "Could not set firewall, try again later")}
    end
  end

  def usage(id) do
    case Hyper.Http.Server.get_vm_usage(id) do
      :not_found ->
        {404, error("Not Found", "Machine with #{id} not found")}

      {:ok, vm_usage} ->
        {200, %{vm_usage: vm_usage}}

      {:error, reason} ->
        {500, error("Internal Server Error", "Could not get VM usage: #{inspect(reason)}")}
    end
  end

  def exec(id, get_argv, get_opts) do
    case Hyper.Http.Server.exec_vm(id, get_argv, get_opts) do
      {:stderr, stderr, code} ->
        {200,
         %{
           status: "stderr",
           output: stderr,
           exit_code: code
         }}

      {:stdout, stdout, code} ->
        {200,
         %{
           status: "stdout",
           output: stdout,
           exit_code: code
         }}

      {:error, _} ->
        {503,
         error(
           "Not Found",
           "Could not execute request on Machine with #{id}, Please try again later"
         )}
    end
  end
end
