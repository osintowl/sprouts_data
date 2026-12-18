if Code.ensure_loaded?(Jido.Action) do
  defmodule SproutsData.Jido.Actions.Search do
    @moduledoc "Jido action for `SproutsData.Search.search/3`. Result key: `:search`."

    @categories ~w(auto company person patent academic_report news_article market_report trend funding_round job_opening)

    use SproutsData.Jido.Action,
      name: "sprouts_search",
      result_key: :search,
      description:
        "Search the SproutsData index for companies, people or documents (patents, news, " <>
          "funding rounds, job openings, ...). Use category \"auto\" to let the engine pick. " <>
          "Billed per page of rows; an empty answer is free.",
      tags: ["search"],
      schema: [
        query: [
          type: :string,
          doc:
            "Natural-language query, e.g. \"payments companies in Germany\". Required for category auto."
        ],
        category: [type: {:in, @categories}, default: "auto", doc: "What to search."],
        mode: [
          type: {:in, ["fast", "auto"]},
          doc:
            "\"fast\" is cheaper but needs a specific category (not auto); \"auto\" (default) plans the query."
        ],
        filters: [
          type: :map,
          doc:
            "Structured filters for the category (not for auto). See list_filter_values for allowed values."
        ],
        sort: [type: {:list, :map}, doc: "Up to 3 of {field, direction: asc|desc}."],
        fields: [type: {:list, :string}, doc: "Columns to return (default all)."],
        limit: [type: :pos_integer, default: 10, doc: "Rows per page, 1-100."],
        cursor: [
          type: :string,
          doc: "next_cursor from the previous page; resend the same arguments with it."
        ],
        include_domains: [type: {:list, :string}, doc: "company/person/job_opening only."],
        exclude_domains: [type: {:list, :string}, doc: "company/person/job_opening only."]
      ]

    @impl true
    def run(params, context) do
      body =
        body(params, [
          :query,
          :category,
          :mode,
          :filters,
          :sort,
          :fields,
          :limit,
          :cursor,
          :include_domains,
          :exclude_domains
        ])

      context |> client() |> SproutsData.Search.search(body) |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.FilterValues do
    @moduledoc "Jido action for search filter values. Result key: `:filter_values`."

    use SproutsData.Jido.Action,
      name: "sprouts_list_filter_values",
      result_key: :filter_values,
      description:
        "List the values a search filter accepts (e.g. industry, technology, seniority, country). " <>
          "Free. Use before building search filters.",
      tags: ["search"],
      schema: [
        name: [
          type: :string,
          required: true,
          doc: "Filter name, e.g. \"industry\", \"country\", \"technology\"."
        ],
        category: [
          type: :string,
          doc: "Document category (patent, trend, ...); omit for company/person filters."
        ],
        search: [type: :string, doc: "Case-insensitive substring to match."],
        page: [type: :pos_integer, doc: "1-indexed page of 20 values."]
      ]

    @impl true
    def run(%{name: name} = params, context) do
      query = body(params, [:search, :page])
      client = client(context)

      case params[:category] do
        nil -> SproutsData.Search.filter_values(client, name, query)
        category -> SproutsData.Search.document_filter_values(client, category, name, query)
      end
      |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.Similar do
    @moduledoc "Jido action for `SproutsData.Similar.similar/3`. Result key: `:similar`."

    use SproutsData.Jido.Action,
      name: "sprouts_similar_companies",
      result_key: :similar,
      description:
        "Find companies similar to 1-10 anchor companies (domains, LinkedIn URLs or names). Billed per page.",
      tags: ["search"],
      schema: [
        anchors: [
          type: {:list, :string},
          required: true,
          doc: "Anchor companies, e.g. [\"acme.com\", \"globex.com\"]."
        ],
        combine: [
          type: {:in, ["and", "or"]},
          default: "and",
          doc: "and: like all anchors together; or: like any one."
        ],
        filters: [type: :map, doc: "Same company filters as search."],
        limit: [type: :pos_integer, default: 10, doc: "Rows per page, 1-100."],
        cursor: [type: :string, doc: "next_cursor from the previous page."]
      ]

    @impl true
    def run(params, context) do
      body =
        params
        |> body([:combine, :filters, :limit, :cursor])
        |> Map.put(:anchors, Enum.map(params.anchors, &%{value: &1}))

      context |> client() |> SproutsData.Similar.similar(body) |> reply(result_key())
    end
  end
end
