defmodule SproutsData.Enrichment do
  @moduledoc """
  Finds emails, phones, domains and LinkedIn URLs for contacts or accounts you already have.

  **Guide:** [Enrichment](enrichment.md).

  * **Lookups** (`lookup/3`): up to 20 records, answered in one call.
  * **Jobs** (`create_job/3`): up to 10,000 records, in the background.

        SproutsData.Enrichment.lookup(client, %{
          fields: ["EMAIL"],
          items: [%{full_name: "Jane Doe", company_domain: "acme.com", external_id: "crm-42"}],
          wait_seconds: 10
        })

        {:ok, %{"job_id" => id}} =
          SproutsData.Enrichment.create_job(client, %{fields: ["EMAIL", "PHONE"], items: items},
            idempotency_key: "import-2026-q1"
          )

        {:ok, _job} = SproutsData.Enrichment.await_job(client, id)
        rows = client |> SproutsData.Enrichment.stream_job_results(id) |> Enum.to_list()

  ## Request fields

    * `:fields`: 1-3 of `"EMAIL"`, `"PHONE"`, `"DOMAIN"`, `"LINKEDIN_URL"`. Required.
    * `:items`: the records. Required. Contacts are identified by `linkedin_url`,
      `person_id`, or a name (`full_name`, or `first_name` + `last_name`) plus
      `company_domain` or `company_name`. Accounts by `company_domain`, `company_name`,
      `linkedin_url` or `company_id`. Set `external_id` to get your own id back on each row.
    * `:entity`: `"contacts"` (default) or `"accounts"`.
    * `:re_enrich`: `false` (default) returns values already known at no charge.
    * `:verify_mode`: contacts only, `"skip"`, `"moderate"` or `"strict"`.

  ## Price

  Per value found: email $0.01, phone $0.09. Nothing found is free. Price a batch with
  `SproutsData.Credits.quote/3` (`operation: "enrichment"`).

  Scopes: `dsp.enrichment.write` to enrich, `dsp.enrichment.read` to read jobs.
  """

  import SproutsData.Resource

  @terminal ~w(completed failed cancelled)

  @doc "The statuses a job ends in: `[\"completed\", \"failed\", \"cancelled\"]`."
  def terminal_statuses, do: @terminal

  @doc """
  Enriches 1-20 items in one call (`POST /v1/enrichment/lookups`).

  Takes the request fields from the module doc, plus `:wait_seconds` (0-20): how long to
  wait for answers. The answer has `status`, `complete`, `results`, `values_found`,
  `used_usd` and a `job_id`. If `complete` is `false`, read the rest of the rows from that
  job with `job_results/4`.

      SproutsData.Enrichment.lookup(client, %{
        entity: "accounts",
        fields: ["LINKEDIN_URL"],
        items: [%{company_domain: "acme.com"}],
        wait_seconds: 15
      })
  """
  @spec lookup(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def lookup(client, params, opts \\ []),
    do: post(client, "/v1/enrichment/lookups", params, opts, auto_idempotency: true)

  @doc """
  Starts a background job for up to 10,000 items (`POST /v1/enrichment/jobs`).

  Takes the request fields from the module doc, plus an optional `:name` label. Answers
  `%{"job_id" => ..., "status" => "queued", "total_rows" => n, "reused" => false}`.

  The API **requires** an `Idempotency-Key`, and the SDK generates one if you don't pass
  `idempotency_key:`. Derive your own from the batch (a file hash, an import id), and a
  retry after a crash returns the same job (`"reused" => true`) instead of starting a
  second one.
  """
  @spec create_job(SproutsData.Client.t(), SproutsData.params(), keyword()) ::
          SproutsData.result()
  def create_job(client, params, opts \\ []) do
    opts = Keyword.put_new_lazy(opts, :idempotency_key, &SproutsData.HTTP.idempotency_key/0)
    post(client, "/v1/enrichment/jobs", params, opts)
  end

  @doc """
  Lists jobs, newest first (`GET /v1/enrichment/jobs`).
  Query: `status` (`queued`, `running`, `cancelling`, `completed`, `failed`, `cancelled`),
  `cursor`, `limit` (1-100).
  """
  @spec list_jobs(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def list_jobs(client, params \\ %{}, opts \\ []),
    do: get(client, "/v1/enrichment/jobs", params, opts)

  @doc "Streams every job, newest first. Takes the same query as `list_jobs/3`."
  @spec stream_jobs(SproutsData.Client.t(), SproutsData.params(), keyword()) :: Enumerable.t()
  def stream_jobs(client, params \\ %{}, opts \\ []),
    do: query_stream(client, "/v1/enrichment/jobs", params, opts)

  @doc """
  Gets a job (`GET /v1/enrichment/jobs/{job_id}`): `status`, `counts`, `fields`,
  `eta_seconds`, `charged_usd`, `created_at`, `finished_at` and `error`.
  """
  @spec get_job(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def get_job(client, job_id, opts \\ []),
    do: get(client, "/v1/enrichment/jobs/#{seg(job_id)}", %{}, opts)

  @doc """
  Reads one page of a job's rows (`GET /v1/enrichment/jobs/{job_id}/results`).
  Query: `cursor`, `limit` (1-500, default 100).

  Each row has `idx`, `input` (with your `external_id`), `outcome` (`found`, `partial`,
  `not_found`, `error`, `cancelled`, `skipped` or `suppressed`), `fields` (a value,
  status and `verified` flag per field), `values_found` and `usd`. Rows are kept 7 days
  after the job ends.
  """
  @spec job_results(SproutsData.Client.t(), String.t(), SproutsData.params(), keyword()) ::
          SproutsData.result()
  def job_results(client, job_id, params \\ %{}, opts \\ []),
    do: get(client, "/v1/enrichment/jobs/#{seg(job_id)}/results", params, opts)

  @doc """
  Streams every row of a job.

      emails =
        client
        |> SproutsData.Enrichment.stream_job_results(job_id, %{limit: 500})
        |> Enum.filter(&(&1["outcome"] in ["found", "partial"]))
        |> Map.new(&{&1["input"]["external_id"], get_in(&1, ["fields", "EMAIL", "value"])})
  """
  @spec stream_job_results(SproutsData.Client.t(), String.t(), SproutsData.params(), keyword()) ::
          Enumerable.t()
  def stream_job_results(client, job_id, params \\ %{}, opts \\ []),
    do: query_stream(client, "/v1/enrichment/jobs/#{seg(job_id)}/results", params, opts)

  @doc "Cancels a job (`POST /v1/enrichment/jobs/{job_id}/cancel`) and answers with the job."
  @spec cancel_job(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def cancel_job(client, job_id, opts \\ []),
    do: post(client, "/v1/enrichment/jobs/#{seg(job_id)}/cancel", %{}, opts, idempotent: true)

  @doc """
  Polls `get_job/3` until the job finishes, and answers with it. Check `job["status"]`.

  Options as `SproutsData.Agents.await_run/3`: `:timeout` (default 10 minutes),
  `:interval`, `:on_progress`. Returns `{:error, %SproutsData.Error{code: "sdk.timeout"}}` if
  the timeout passes first.
  """
  @spec await_job(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def await_job(client, job_id, opts \\ []) do
    SproutsData.Poll.until(
      fn -> get_job(client, job_id, Keyword.drop(opts, [:timeout, :interval, :on_progress])) end,
      &(&1["status"] in @terminal),
      opts
    )
  end
end
