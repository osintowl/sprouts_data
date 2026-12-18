if Code.ensure_loaded?(Jido.Action) do
  defmodule SproutsData.Jido.Actions.LookupCompanies do
    @moduledoc "Jido action for `SproutsData.Entities.companies/3`. Result key: `:companies`."

    use SproutsData.Jido.Action,
      name: "sprouts_lookup_companies",
      result_key: :companies,
      description:
        "Fetch full company records by id, domain, LinkedIn URL or name. $0.01 per value found " <>
          "(free if unlocked in the last 90 days).",
      tags: ["entities"],
      schema: [
        ids: [
          type: {:list, :string},
          required: true,
          doc: "Values to look up (≤50, or ≤1000 by id)."
        ],
        by: [
          type: {:in, ~w(auto id domain li_url name)},
          default: "auto",
          doc: "How to read each value."
        ]
      ]

    @impl true
    def run(params, context) do
      context
      |> client()
      |> SproutsData.Entities.companies(body(params, [:ids, :by]))
      |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.LookupPeople do
    @moduledoc "Jido action for `SproutsData.Entities.people/3`. Result key: `:people`."

    use SproutsData.Jido.Action,
      name: "sprouts_lookup_people",
      result_key: :people,
      description:
        "Fetch full person records by search id or LinkedIn URL, or by name with an optional employer. " <>
          "$0.01 per value found.",
      tags: ["entities"],
      schema: [
        ids: [
          type: {:list, :string},
          doc:
            "LinkedIn profile URLs (from a search row's lookup_ref.id). Search row ids are not lookup ids."
        ],
        names: [
          type: {:list, :map},
          doc:
            "People by name: [{\"name\": \"Jane Doe\", \"company\": \"acme.com\"}]. Used instead of ids."
        ],
        by: [
          type: {:in, ~w(auto id li_url name)},
          default: "auto",
          doc: "How to read each value."
        ]
      ]

    @impl true
    def run(params, context) do
      ids = params[:names] || params[:ids] || []
      by = if params[:names], do: "name", else: params.by

      context
      |> client()
      |> SproutsData.Entities.people(%{ids: ids, by: by})
      |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.LookupDocuments do
    @moduledoc "Jido action for the document lookups in `SproutsData.Entities`. Result key: `:documents`."

    @kinds Map.new(
             ~w(patents trends academic_reports news market_reports fundings job_openings)a,
             &{Atom.to_string(&1), &1}
           )

    use SproutsData.Jido.Action,
      name: "sprouts_lookup_documents",
      result_key: :documents,
      description:
        "Fetch full documents (patents, trends, news, fundings, job openings, ...) by id or name.",
      tags: ["entities"],
      schema: [
        kind: [type: {:in, Map.keys(@kinds)}, required: true, doc: "Document kind."],
        ids: [
          type: {:list, :string},
          required: true,
          doc: "Document ids from search (or names where supported)."
        ],
        by: [type: {:in, ~w(auto id name)}, default: "auto", doc: "How to read each value."]
      ]

    @impl true
    def run(params, context) do
      kind = Map.fetch!(@kinds, params.kind)

      context
      |> client()
      |> SproutsData.Entities.lookup(kind, body(params, [:ids, :by]))
      |> reply(result_key())
    end
  end
end
