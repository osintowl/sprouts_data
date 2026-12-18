defmodule SproutsData.Similar do
  @moduledoc """
  Finds companies similar to 1-10 anchor companies (`POST /v1/similar`).

  **Guide:** [Searching](searching.md#similar-companies).

      SproutsData.Similar.similar(client, %{
        anchors: [%{value: "acme.com"}, %{value: "globex.com", weight: 0.5}],
        combine: "or",
        limit: 20
      })

  ## Params

    * `:anchors`: 1-10 of `%{value: ..., by: "auto" | "domain" | "li_url" | "name", weight: 0..1}`. Required.
    * `:combine`: `"and"` (default; like all the anchors together) or `"or"` (like any one).
    * `:filters`: the same company filters as `SproutsData.Search.search/3`.
    * `:fields`, `:limit` (1-100), `:cursor`.

  ## Price

  $0.02 up to 10 rows, then $0.01 per 10 rows. An empty page is free.

  Scope: `dsp.search.read`.
  """

  import SproutsData.Resource

  @doc "Returns one page of similar companies. See the module doc for params."
  @spec similar(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def similar(client, params, opts \\ []) do
    post(client, "/v1/similar", params, opts, auto_idempotency: true)
  end

  @doc """
  Streams similar companies across pages. Each page is billed, so bound it with `Enum.take/2`.

      client |> SproutsData.Similar.stream(%{anchors: [%{value: "acme.com"}], limit: 100}) |> Enum.take(200)
  """
  @spec stream(SproutsData.Client.t(), SproutsData.params(), keyword()) :: Enumerable.t()
  def stream(client, params, opts \\ []) do
    body_stream(client, "/v1/similar", params, opts, auto_idempotency: true)
  end
end
