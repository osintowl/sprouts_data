if Code.ensure_loaded?(Jido.Action) do
  defmodule SproutsData.Jido.Actions.Enrich do
    @moduledoc "Jido action for `SproutsData.Enrichment.lookup/3`. Result key: `:enrichment`."

    @fields ~w(EMAIL PHONE DOMAIN LINKEDIN_URL)

    use SproutsData.Jido.Action,
      name: "sprouts_enrich",
      result_key: :enrichment,
      description:
        "Find emails, phones, domains or LinkedIn URLs for up to 20 contacts or accounts. " <>
          "Billed per value found (email $0.01, phone $0.09).",
      tags: ["enrichment"],
      schema: [
        fields: [
          type: {:list, {:in, @fields}},
          required: true,
          doc: "1-3 of EMAIL, PHONE, DOMAIN, LINKEDIN_URL."
        ],
        items: [
          type: {:list, :map},
          required: true,
          doc:
            "Records. Contacts: linkedin_url, person_id, or full_name/first_name+last_name with " <>
              "company_domain or company_name. Accounts: company_domain, company_name, linkedin_url."
        ],
        entity: [type: {:in, ["contacts", "accounts"]}, default: "contacts", doc: "Record kind."],
        wait_seconds: [type: :integer, default: 15, doc: "Seconds to wait for answers (0-20)."]
      ]

    @impl true
    def run(params, context) do
      body = body(params, [:fields, :items, :entity, :wait_seconds])
      context |> client() |> SproutsData.Enrichment.lookup(body) |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.StartEnrichmentJob do
    @moduledoc """
    Jido action for `SproutsData.Enrichment.create_job/3`. Result key: `:enrichment_job`.

    Pass `idempotency_key` (e.g. derived from your batch id) so a retried instruction
    can't start the job twice.
    """

    use SproutsData.Jido.Action,
      name: "sprouts_start_enrichment_job",
      result_key: :enrichment_job,
      description: "Start a background enrichment job for up to 10,000 records.",
      tags: ["enrichment"],
      schema: [
        fields: [
          type: {:list, {:in, ~w(EMAIL PHONE DOMAIN LINKEDIN_URL)}},
          required: true,
          doc: "Values to find."
        ],
        items: [
          type: {:list, :map},
          required: true,
          doc: "Records (same shape as sprouts_enrich)."
        ],
        entity: [type: {:in, ["contacts", "accounts"]}, default: "contacts", doc: "Record kind."],
        name: [type: :string, doc: "A label for the job."],
        idempotency_key: [type: :string, doc: "Stable key so retries don't start a second job."]
      ]

    @impl true
    def run(params, context) do
      opts = if params[:idempotency_key], do: [idempotency_key: params.idempotency_key], else: []

      context
      |> client()
      |> SproutsData.Enrichment.create_job(body(params, [:fields, :items, :entity, :name]), opts)
      |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.GetEnrichmentJob do
    @moduledoc "Jido action for `SproutsData.Enrichment.get_job/3`. Result key: `:enrichment_job`."

    use SproutsData.Jido.Action,
      name: "sprouts_get_enrichment_job",
      result_key: :enrichment_job,
      description: "Get an enrichment job's status and counts.",
      tags: ["enrichment"],
      schema: [job_id: [type: :string, required: true, doc: "The job_id."]]

    @impl true
    def run(%{job_id: id}, context),
      do: context |> client() |> SproutsData.Enrichment.get_job(id) |> reply(result_key())
  end

  defmodule SproutsData.Jido.Actions.EnrichmentJobResults do
    @moduledoc "Jido action for `SproutsData.Enrichment.job_results/4`. Result key: `:enrichment_results`."

    use SproutsData.Jido.Action,
      name: "sprouts_enrichment_job_results",
      result_key: :enrichment_results,
      description: "Page through an enrichment job's rows.",
      tags: ["enrichment"],
      schema: [
        job_id: [type: :string, required: true, doc: "The job_id."],
        limit: [type: :pos_integer, default: 100, doc: "Rows per page, 1-500."],
        cursor: [type: :string, doc: "next_cursor from the previous page."]
      ]

    @impl true
    def run(%{job_id: id} = params, context) do
      context
      |> client()
      |> SproutsData.Enrichment.job_results(id, body(params, [:limit, :cursor]))
      |> reply(result_key())
    end
  end
end
