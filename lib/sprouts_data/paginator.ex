defmodule SproutsData.Paginator do
  @moduledoc """
  Lazy streams over cursor-paged answers.

  Every `stream*` function in the SDK is built on this. Streams fetch a page only when
  the previous one is consumed, so `Enum.take(stream, 25)` costs only the pages needed
  for 25 rows. **Billed routes charge per page**: take what you need, not `Enum.to_list/1`.

  A failed page raises `SproutsData.Error` (streams cannot return error tuples).

  Paging stops when `next_cursor` is null, or when the answer says `has_more: false`.
  """

  alias SproutsData.Error

  @doc """
  Streams items from successive pages.

  `fetch` gets the cursor (`nil` first) and returns `{:ok, page} | {:error, error}`.
  Items are read from `"results"` (or `"items"`), unless `:items_key` is given.
  """
  @spec stream((String.t() | nil -> {:ok, map()} | {:error, Error.t()}), keyword()) ::
          Enumerable.t()
  def stream(fetch, opts \\ []) do
    fetch |> pages() |> Stream.flat_map(&items(&1, opts[:items_key]))
  end

  @doc "Streams whole pages (maps) instead of items."
  @spec pages((String.t() | nil -> {:ok, map()} | {:error, Error.t()})) :: Enumerable.t()
  def pages(fetch) do
    Stream.unfold({:start, nil}, fn
      :done ->
        nil

      {_, cursor} ->
        case fetch.(cursor) do
          {:ok, page} -> {page, next(page)}
          {:error, %Error{} = error} -> raise error
        end
    end)
  end

  defp next(%{"next_cursor" => cursor} = page) when is_binary(cursor) and cursor != "" do
    if page["has_more"] == false, do: :done, else: {:cont, cursor}
  end

  defp next(_), do: :done

  defp items(page, nil), do: page["results"] || page["items"] || []
  defp items(page, key), do: Map.get(page, key) || []
end
