defmodule Hyper.Http.Handlers.Health do
  @moduledoc """
    Handlers for healthy and ready endpoints
  """

  import Hyper.Http.Api, only: [error: 2]

  def live do
    {200, %{status: "Hyper System is live"}}
  end

  def ready do
    case Hyper.Http.Server.ready() do
      :ok ->
        {200, %{status: "Hyper System DB and Cluster are ready"}}

      :error ->
        {503,
         error(
           "Internal Server Error",
           "Hyper System DB and Cluster not ready, Please try again later"
         )}
    end
  end
end
