defmodule SproutsData.Lists do
  @moduledoc """
  Saved lists of records in your workspace (also visible in the dashboard).

  **Guide:** [Lists and exports](lists-and-exports.md).

      {:ok, list} = SproutsData.Lists.create(client, %{name: "Target accounts", category: "company"})
      {:ok, _} = SproutsData.Lists.add_items(client, list["id"], [%{category: "company", id: "acme.com"}])
      client |> SproutsData.Lists.stream_items(list["id"]) |> Enum.to_list()

  Items are `%{category: ..., id: ...}`, 1-1,000 per call. For companies the `id` can be
  a domain, a LinkedIn page or a `company_ref`. For people, use a LinkedIn profile URL.
  For documents, use the search `id`. Export a list as CSV with
  `SproutsData.Exports.export_list/4`.

  Scopes: `dsp.lists.read`, `dsp.lists.write`.
  """

  import SproutsData.Resource

  @doc "All lists (`GET /v1/lists`), with `saved_items` and `saved_items_cap` for the workspace."
  @spec list(SproutsData.Client.t(), keyword()) :: SproutsData.result()
  def list(client, opts \\ []), do: get(client, "/v1/lists", %{}, opts)

  @doc """
  Creates a list (`POST /v1/lists`) and answers with it (`id`, `name`, `category`,
  `item_count`, ...).

  Params: `:name` (1-120 chars, required), `:category` (any search category. Leave it out
  and the first items set it).
  """
  @spec create(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def create(client, params, opts \\ []), do: post(client, "/v1/lists", params, opts)

  @doc "Renames a list (`PATCH /v1/lists/{list_id}`) and answers with it."
  @spec rename(SproutsData.Client.t(), String.t(), String.t(), keyword()) :: SproutsData.result()
  def rename(client, list_id, name, opts \\ []),
    do: patch(client, "/v1/lists/#{seg(list_id)}", %{name: name}, opts)

  @doc "Deletes a list (`DELETE /v1/lists/{list_id}`). Answers `{:ok, nil}`."
  @spec delete(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def delete(client, list_id, opts \\ []),
    do: SproutsData.Resource.delete(client, "/v1/lists/#{seg(list_id)}", nil, opts)

  @doc "One page of a list's items (`GET /v1/lists/{list_id}/items`). Query: `cursor`, `limit` (1-100, default 25)."
  @spec items(SproutsData.Client.t(), String.t(), SproutsData.params(), keyword()) ::
          SproutsData.result()
  def items(client, list_id, params \\ %{}, opts \\ []),
    do: get(client, "/v1/lists/#{seg(list_id)}/items", params, opts)

  @doc "Streams every item in a list."
  @spec stream_items(SproutsData.Client.t(), String.t(), SproutsData.params(), keyword()) ::
          Enumerable.t()
  def stream_items(client, list_id, params \\ %{}, opts \\ []),
    do: query_stream(client, "/v1/lists/#{seg(list_id)}/items", params, opts)

  @doc """
  Adds items to a list (`POST /v1/lists/{list_id}/items`).

  Answers with `added`, `already_present`, `not_found`, `suppressed` and `saved_list`.
  Items already in the list are reported, not errors.
  """
  @spec add_items(SproutsData.Client.t(), String.t(), [map()], keyword()) :: SproutsData.result()
  def add_items(client, list_id, items, opts \\ []),
    do: post(client, "/v1/lists/#{seg(list_id)}/items", %{items: items}, opts, idempotent: true)

  @doc "Removes items from a list (`DELETE /v1/lists/{list_id}/items`). Answers with `removed` and `saved_list`."
  @spec remove_items(SproutsData.Client.t(), String.t(), [map()], keyword()) ::
          SproutsData.result()
  def remove_items(client, list_id, items, opts \\ []),
    do:
      SproutsData.Resource.delete(
        client,
        "/v1/lists/#{seg(list_id)}/items",
        %{items: items},
        opts
      )
end
