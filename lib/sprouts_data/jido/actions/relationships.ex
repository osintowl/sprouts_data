if Code.ensure_loaded?(Jido.Action) do
  defmodule SproutsData.Jido.Actions.AskRelationships do
    @moduledoc "Jido action for `SproutsData.Relationships.ask/3`. Result key: `:relationships`."

    use SproutsData.Jido.Action,
      name: "sprouts_ask_relationships",
      result_key: :relationships,
      description:
        "Answer a relationship question in plain words, e.g. \"Who at Acme used to work at Initech?\" " <>
          "Billed per page.",
      tags: ["relationships"],
      schema: [
        query: [type: :string, required: true, doc: "The question."],
        limit: [type: :pos_integer, default: 10, doc: "Rows per page, 1-100."],
        cursor: [type: :string, doc: "next_cursor from the previous page."]
      ]

    @impl true
    def run(params, context) do
      context
      |> client()
      |> SproutsData.Relationships.ask(body(params, [:query, :limit, :cursor]))
      |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.FindConnections do
    @moduledoc "Jido action for `SproutsData.Relationships.connections/3`. Result key: `:connections`."

    use SproutsData.Jido.Action,
      name: "sprouts_find_connections",
      result_key: :connections,
      description:
        "People connected between two companies (overlapping or shared past employers/schools). Billed per page.",
      tags: ["relationships"],
      schema: [
        companies: [
          type: {:list, :string},
          required: true,
          doc: "One or two companies (domain, LinkedIn URL or name)."
        ],
        connection_basis: [
          type: {:in, ["overlapping", "shared"]},
          default: "overlapping",
          doc: "overlapping: at the same place at the same time."
        ],
        institution_type: [
          type: {:in, ["employment", "education"]},
          doc: "Restrict to jobs or schools."
        ],
        exclude_current: [type: :boolean, doc: "Leave out people currently at both."],
        limit: [type: :pos_integer, default: 10, doc: "Rows per page, 1-100."],
        cursor: [type: :string, doc: "next_cursor from the previous page."]
      ]

    @impl true
    def run(params, context) do
      body =
        params
        |> body([:connection_basis, :institution_type, :exclude_current, :limit, :cursor])
        |> Map.put(:companies, Enum.map(params.companies, &%{value: &1}))

      context |> client() |> SproutsData.Relationships.connections(body) |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.Reach do
    @moduledoc "Jido action for `SproutsData.Relationships.reach/3`. Result key: `:reach`."

    use SproutsData.Jido.Action,
      name: "sprouts_reach",
      result_key: :reach,
      description:
        "Who one person (by LinkedIn URL) can reach at a target company. Billed per page.",
      tags: ["relationships"],
      schema: [
        person_li_url: [type: :string, required: true, doc: "The person's LinkedIn profile URL."],
        target_company: [
          type: :string,
          required: true,
          doc: "Target company (domain, LinkedIn URL or name)."
        ],
        people: [
          type: :map,
          doc: "Narrow the people reached: {country: [], department: [], seniority: []}."
        ],
        limit: [type: :pos_integer, default: 10, doc: "Rows per page, 1-100."],
        cursor: [type: :string, doc: "next_cursor from the previous page."]
      ]

    @impl true
    def run(params, context) do
      body =
        params
        |> body([:people, :limit, :cursor])
        |> Map.merge(%{
          person: %{li_url: params.person_li_url},
          target_company: %{value: params.target_company}
        })

      context |> client() |> SproutsData.Relationships.reach(body) |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.SharedInstitutions do
    @moduledoc "Jido action for `SproutsData.Relationships.institutions/3`. Result key: `:institutions`."

    use SproutsData.Jido.Action,
      name: "sprouts_shared_institutions",
      result_key: :institutions,
      description: "Employers and schools two companies' people share. $0.02 flat.",
      tags: ["relationships"],
      schema: [
        companies: [
          type: {:list, :string},
          required: true,
          doc: "Exactly two companies (domain, LinkedIn URL or name)."
        ],
        institution_type: [
          type: {:in, ["employment", "education"]},
          doc: "Restrict to jobs or schools."
        ],
        limit: [type: :pos_integer, doc: "Max institutions (default 200)."]
      ]

    @impl true
    def run(params, context) do
      body =
        params
        |> body([:institution_type, :limit])
        |> Map.put(:companies, Enum.map(params.companies, &%{value: &1}))

      context |> client() |> SproutsData.Relationships.institutions(body) |> reply(result_key())
    end
  end
end
