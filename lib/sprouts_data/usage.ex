defmodule SproutsData.Usage do
  @moduledoc """
  What the workspace has called and spent: a per-call history, and totals over a window.

  **Guide:** [Errors, retries and billing](errors-retries-and-billing.md#billing).

      client
      |> SproutsData.Usage.stream_history(%{limit: 100})
      |> Enum.take(20)
      |> Enum.map(&{&1["occurred_at"], &1["action_type"], &1["status"], &1["charged_usd"]})

  The usage history is the reliable record of cost. Some answers (org charts, for example)
  don't carry `meta.charged_usd`, but every call is in the history.

  ## Time window

  `:from` and `:to` are ISO 8601 date-times (strings or `DateTime`s). The window defaults
  to the last 30 days, can't be longer than 90, and `from` must come before `to`.

  Scope: `dsp.usage.read`.
  """

  import SproutsData.Resource

  @doc """
  One page of the usage history, newest first (`GET /v1/usage/history`).

  Query: `cursor`, `limit` (1-100, default 25), `action_type` (e.g. `"dsp.search"`,
  `"dsp.org_chart"`, `"dsp.agents"`, `"dsp.tools.run"`), `from`, `to`.

  Each row has `id`, `occurred_at`, `action_type`, `status` (`"ok"`, `"failed"` or
  `"pending"`), `charged_usd`, `latency_ms`, `result_count`, `query`, `error_code` and
  `actor_type`. Pages end when `next_cursor` is `nil`.
  """
  @spec history(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def history(client, params \\ %{}, opts \\ []),
    do: get(client, "/v1/usage/history", params, opts)

  @doc "Streams the usage history, newest first. Takes the same query as `history/3`."
  @spec stream_history(SproutsData.Client.t(), SproutsData.params(), keyword()) :: Enumerable.t()
  def stream_history(client, params \\ %{}, opts \\ []),
    do: query_stream(client, "/v1/usage/history", params, opts)

  @doc "One usage-history entry by its `id` (`GET /v1/usage/history/{run_id}`)."
  @spec run(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def run(client, run_id, opts \\ []),
    do: get(client, "/v1/usage/history/#{seg(run_id)}", %{}, opts)

  @doc """
  Totals over a window (`GET /v1/usage/metrics`). Query: `from`, `to`.

  The answer has `total_requests`, `total_ok`, `total_failed`, `total_pending`,
  `total_usd`, `period_from`, `period_to` and `buckets` (the totals over time).
  """
  @spec metrics(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def metrics(client, params \\ %{}, opts \\ []),
    do: get(client, "/v1/usage/metrics", params, opts)
end
