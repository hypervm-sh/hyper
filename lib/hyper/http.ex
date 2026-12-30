defmodule Hyper.Http do
  @moduledoc """
    Public Http Interface to a Hyper Cluster
  """

  require Logger
  alias Hyper.Cfg.Http, as: Config

  @doc """
  Processes for serving the HTTP API.
  """
  @spec server_children :: [{module(), keyword()}]
  def server_children do
    config = Config.load()

    if config.enabled do
      server_opts = Config.server_options(config)
      log_startup(config, server_opts)
      [{Plug.Cowboy, server_opts}]
    else
      []
    end
  end

  defp log_startup(config, server_opts) do
    opts = Keyword.get(server_opts, :options, [])
    ip = Keyword.get(opts, :ip, {127, 0, 0, 1}) |> :inet.ntoa() |> to_string()
    port = Keyword.get(opts, :port, config.port)
    scheme = Keyword.get(server_opts, :scheme, :http)
    plug = Keyword.get(server_opts, :plug)

    Logger.info("Running #{inspect(plug)} with Cowboy using #{scheme}://#{ip}:#{port}")
  end
end
