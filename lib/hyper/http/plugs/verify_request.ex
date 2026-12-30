defmodule Hyper.Http.Plugs.VerifyRequest do
  @moduledoc """
   Verify specific fields in a request body
  """

  defmodule IncompleteRequestError do
    @moduledoc """
      Error raised when a required field is missing.
    """
    defexception message: "", plug_status: 400
  end

  def init(options), do: options

  def call(conn, opts) do
    rules = opts[:required_fields] || %{}

    case Enum.find(rules, fn {{m, pattern}, _} ->
           m == conn.method and path_matches?(pattern, conn.request_path)
         end) do
      nil ->
        conn

      {_rule, fields} ->
        verify_request!(conn.body_params, fields)
        conn
    end
  end

  @spec verify_request!(term(), [String.t()]) :: :ok
  def verify_request!(params, fields) when is_map(params) and not is_struct(params) do
    case Enum.filter(fields, &blank?(Map.get(params, &1))) do
      [] ->
        :ok

      _missing ->
        raise IncompleteRequestError,
          message: "missing required field(s): #{Enum.join(fields, ", ")}"
    end
  end

  def verify_request!(_not_a_map, fields) do
    raise IncompleteRequestError,
      message: "missing required field(s): #{Enum.join(fields, ", ")}"
  end

  defp blank?(nil), do: true
  defp blank?(""), do: true
  defp blank?(_), do: false

  defp path_matches?(pattern, path) do
    split_path = String.split(pattern, "/", trim: true)
    split_segment = String.split(path, "/", trim: true)

    length(split_path) == length(split_segment) and
      Enum.zip(split_path, split_segment)
      |> Enum.all?(fn {a, b} -> String.starts_with?(a, ":") or a == b end)
  end
end
