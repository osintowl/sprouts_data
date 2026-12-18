if Code.ensure_loaded?(Jido.Action) do
  defmodule SproutsData.Jido.Actions.OrgChart do
    @moduledoc "Jido action for `SproutsData.OrgChart`. Result key: `:org_chart`."

    use SproutsData.Jido.Action,
      name: "sprouts_org_chart",
      result_key: :org_chart,
      description:
        "A company's org chart (headcount by department x seniority), or its people by department " <>
          "or by location. $0.01 per call that found something.",
      tags: ["org_chart"],
      schema: [
        domain: [
          type: :string,
          doc: "Company domain. Give exactly one of domain, linkedin_url, company_ref."
        ],
        linkedin_url: [type: :string, doc: "Company LinkedIn page."],
        company_ref: [type: :string, doc: "A company_ref returned by this API."],
        view: [
          type: {:in, ["chart", "departments", "locations"]},
          default: "chart",
          doc: "Which breakdown."
        ],
        filters: [
          type: :map,
          doc: "departments, seniorities, job_titles, locations, query: {text, field}, ..."
        ],
        metrics: [type: {:list, {:in, ["new_joiners", "job_openings"]}}, doc: "chart view only."]
      ]

    @impl true
    def run(params, context) do
      client = client(context)
      body = body(params, [:domain, :linkedin_url, :company_ref, :filters])

      case params.view do
        "chart" -> SproutsData.OrgChart.get(client, Map.merge(body, body(params, [:metrics])))
        "departments" -> SproutsData.OrgChart.departments(client, body)
        "locations" -> SproutsData.OrgChart.locations(client, body)
      end
      |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.OrgChartPeople do
    @moduledoc "Jido action for `SproutsData.OrgChart.people/3`. Result key: `:org_chart_people`."

    use SproutsData.Jido.Action,
      name: "sprouts_org_chart_people",
      result_key: :org_chart_people,
      description:
        "The people in one cell of a company's org chart (a department and/or seniority).",
      tags: ["org_chart"],
      schema: [
        domain: [
          type: :string,
          doc: "Company domain. Give exactly one of domain, linkedin_url, company_ref."
        ],
        linkedin_url: [type: :string, doc: "Company LinkedIn page."],
        company_ref: [type: :string, doc: "A company_ref returned by this API."],
        department: [type: :string, doc: "Department of the cell (\"unknown\" for none)."],
        seniority: [type: :string, doc: "Seniority of the cell."],
        subdepartment: [type: :string, doc: "Sub-department of the cell."],
        filters: [type: :map, doc: "Same filters as sprouts_org_chart."],
        limit: [type: :pos_integer, default: 10, doc: "Rows per page, 1-100."],
        cursor: [type: :string, doc: "next_cursor from the previous page."]
      ]

    @impl true
    def run(params, context) do
      body =
        params
        |> body([:domain, :linkedin_url, :company_ref, :filters, :limit, :cursor])
        |> Map.put(:cell, body(params, [:department, :seniority, :subdepartment]))

      context |> client() |> SproutsData.OrgChart.people(body) |> reply(result_key())
    end
  end
end
