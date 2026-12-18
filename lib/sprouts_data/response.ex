defmodule SproutsData.Response do
  @moduledoc """
  A full HTTP answer, returned instead of the bare body when a call is made with `raw: true`.
  """
  defstruct [:status, :headers, :body, :request_id]

  @type t :: %__MODULE__{
          status: pos_integer(),
          headers: %{optional(String.t()) => [String.t()]},
          body: term(),
          request_id: String.t() | nil
        }
end
