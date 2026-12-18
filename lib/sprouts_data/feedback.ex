defmodule SproutsData.Feedback do
  @moduledoc """
  Report results that are wrong or missing (or good), and vote on answers. Reports go to
  SproutsData's data team.

      SproutsData.Feedback.report(client, %{
        target: %{kind: "result", entity_id: "acme.com", entity_type: "company"},
        sentiment: "bad",
        comment: "Not a payments company: it sells point-of-sale hardware.",
        subject_ref: %{kind: "request", id: page["meta"]["request_id"]}
      })

  Tie a report to the call it's about with `subject_ref` (a `request_id` from the
  answer's `meta`, or an agent `run_id`).
  """

  import SproutsData.Resource

  @doc """
  Reports a result or result set (`POST /v1/feedback`).

  ## Params

    * `:target`: `%{kind: "result" | "result_set", entity_id: ..., entity_type: ...}`. Required.
    * `:sentiment`: `"bad"` (default) or `"good"`.
    * `:comment`: up to 5,000 chars.
    * `:expected`: `%{note: ..., should_include: [...], should_exclude: [...]}`.
    * `:subject_ref`: `%{kind: "request" | "agent_run", id: ...}`.
    * `:tags`: up to 10, from `tags/2`.

  Carries an automatic idempotency key, so a retried report is recorded once.
  """
  @spec report(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def report(client, params, opts \\ []),
    do: post(client, "/v1/feedback", params, opts, auto_idempotency: true)

  @doc "The workspace's reports (`GET /v1/feedback`). Query: `cursor`, `limit` (1-100)."
  @spec list(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def list(client, params \\ %{}, opts \\ []), do: get(client, "/v1/feedback", params, opts)

  @doc "The tags a report can carry (`GET /v1/feedback/tags`)."
  @spec tags(SproutsData.Client.t(), keyword()) :: SproutsData.result()
  def tags(client, opts \\ []), do: get(client, "/v1/feedback/tags", %{}, opts)

  @doc """
  Votes on an answer, or on one result in it (`PUT /v1/feedback/votes`).

  Params: `:request_id` (required), `:level` (`"result_set"` or `"result"`, required),
  `:vote` (`"like"`, `"dislike"` or `"flag"`, required), `:entity_category` (required),
  `:entity_id` (needed for `"result"`), `:reason_code`, `:text`.
  """
  @spec vote(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def vote(client, params, opts \\ []), do: put(client, "/v1/feedback/votes", params, opts)

  @doc "The votes on one answer (`GET /v1/feedback/votes?request_id=...`)."
  @spec votes(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def votes(client, request_id, opts \\ []),
    do: get(client, "/v1/feedback/votes", %{request_id: request_id}, opts)
end
