defmodule SproutsData.SSE do
  @moduledoc """
  Minimal `text/event-stream` parser for agent-run progress streams.

  Frames look like `id: N`, `event: <name>`, `data: <json>`, then a blank line. Lines
  starting with `:` are heartbeats and are dropped.
  """

  defmodule Event do
    @moduledoc "One server-sent event. `data` is decoded JSON when possible, else the raw string."
    defstruct [:id, :event, :data]
    @type t :: %__MODULE__{id: String.t() | nil, event: String.t(), data: term()}
  end

  @doc """
  Parses as many complete events as `buffer` holds.

  Returns `{events, rest}`; feed `rest` back in front of the next chunk.
  """
  @spec parse(binary()) :: {[Event.t()], binary()}
  def parse(buffer) do
    buffer = String.replace(buffer, "\r\n", "\n")
    frames = String.split(buffer, "\n\n")
    {complete, [rest]} = Enum.split(frames, -1)

    events =
      complete
      |> Enum.map(&parse_frame/1)
      |> Enum.reject(&is_nil/1)

    {events, rest}
  end

  defp parse_frame(frame) do
    fields =
      frame
      |> String.split("\n")
      |> Enum.reject(&(&1 == "" or String.starts_with?(&1, ":")))
      |> Enum.map(&split_field/1)

    data_lines = for {"data", v} <- fields, do: v

    if fields == [] do
      nil
    else
      %Event{
        id: last(fields, "id"),
        event: last(fields, "event") || "message",
        data: decode(Enum.join(data_lines, "\n"))
      }
    end
  end

  defp split_field(line) do
    case String.split(line, ":", parts: 2) do
      [name, value] -> {name, String.replace_prefix(value, " ", "")}
      [name] -> {name, ""}
    end
  end

  defp last(fields, name) do
    fields |> Enum.filter(&(elem(&1, 0) == name)) |> List.last() |> then(&(&1 && elem(&1, 1)))
  end

  defp decode(""), do: nil

  defp decode(data) do
    case Jason.decode(data) do
      {:ok, decoded} -> decoded
      _ -> data
    end
  end
end
