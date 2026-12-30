defmodule Hyper.Http.Api do
  @moduledoc """
   shared helpers used across the http layer
  """

  def send_json_response(conn, status, body) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.put_resp_header("cache-control", "no-store")
    |> Plug.Conn.send_resp(status, Jason.encode!(body))
  end

  def error(code, message), do: %{error: %{code: code, message: message}}
end
