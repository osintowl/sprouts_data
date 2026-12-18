defmodule SproutsData.OrgChart do
  @moduledoc """
  A company's org chart: headcount by department and seniority, by place, and the people
  in each cell.

  **Guide:** [Companies and people](companies-and-people.md#org-charts).

      {:ok, chart} = SproutsData.OrgChart.get(client, %{domain: "acme.com", metrics: ["new_joiners", "job_openings"]})

      chart["department_totals"]   # [%{"code" => "engineering_software", "label" => "Engineering / Software", "count" => 1900}, ...]
      chart["cells"]               # department × seniority, each with count, new_joiners, job_openings

  ## Shared params

  Identify the company with **exactly one** of:

    * `:domain`
    * `:linkedin_url`
    * `:company_ref`: from an earlier answer of this API

  Optional:

    * `:filters`: `departments`, `seniorities`, `subdepartments`, `job_titles`,
      `employment_types`, `governance_levels`, `has_direct_access_to_c_suite`, `locations`
      (`%{include: ..., exclude: ...}`, places in lower case) and `query`
      (`%{text: ..., field: "auto" | "name" | "title" | "linkedin" | "location" | "seniority" | "department"}`).
      Values within a filter are OR'd. Separate filters are AND'd. Codes come from `taxonomy/1`.
    * `:include_suspects`: also count profiles suspected stale (default `false`).

  ## Price

  $0.01 per call that finds something. The taxonomy is free. These answers have no
  `meta.charged_usd`, so see the cost in `SproutsData.Usage.history/3`.
  """

  import SproutsData.Resource

  @doc """
  The org chart (`POST /v1/org-chart`). Takes the shared params plus `:metrics`: any of
  `"new_joiners"` and `"job_openings"`, which add those counts to each cell.

  The answer has `company`, `total`, `coverage` (`profiles` vs. `employee_count`),
  `department_totals`, `seniority_totals`, `cells`, `subdepartments`, `new_joiners_total`,
  `job_openings_total` and data-version fields.
  """
  @spec get(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def get(client, params, opts \\ []), do: billed(client, "/v1/org-chart", params, opts)

  @doc "Headcount by department and sub-department (`POST /v1/org-chart/departments`). Takes the shared params."
  @spec departments(SproutsData.Client.t(), SproutsData.params(), keyword()) ::
          SproutsData.result()
  def departments(client, params, opts \\ []),
    do: billed(client, "/v1/org-chart/departments", params, opts)

  @doc "Headcount by country and place (`POST /v1/org-chart/locations`). Takes the shared params."
  @spec locations(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def locations(client, params, opts \\ []),
    do: billed(client, "/v1/org-chart/locations", params, opts)

  @doc """
  The people one cell of the chart counts (`POST /v1/org-chart/people`).

  Takes the shared params, plus:

    * `:cell`: `%{department: ..., seniority: ..., subdepartment: ...}`, using codes, or
      `"unknown"` for no value on that axis. Required.
    * `:limit` (1-100, default 10), `:cursor`.

      SproutsData.OrgChart.people(client, %{domain: "acme.com", cell: %{department: "engineering_software", seniority: "vp"}})
  """
  @spec people(SproutsData.Client.t(), SproutsData.params(), keyword()) :: SproutsData.result()
  def people(client, params, opts \\ []), do: billed(client, "/v1/org-chart/people", params, opts)

  @doc """
  Streams the people in a cell across pages. Each page is billed.

      client
      |> SproutsData.OrgChart.stream_people(%{domain: "acme.com", cell: %{department: "engineering_software"}, limit: 100})
      |> Enum.take(250)
  """
  @spec stream_people(SproutsData.Client.t(), SproutsData.params(), keyword()) :: Enumerable.t()
  def stream_people(client, params, opts \\ []),
    do: body_stream(client, "/v1/org-chart/people", params, opts, auto_idempotency: true)

  @doc """
  The department, sub-department, seniority, employment-type and governance-level codes
  that the filters and cells take (`GET /v1/org-chart/taxonomy`). Free.

  Seniority codes include `c_suite`, `vp`, `director_head`, `manager`, `ic`, `entry`,
  `in_training` and `unknown`.
  """
  @spec taxonomy(SproutsData.Client.t(), keyword()) :: SproutsData.result()
  def taxonomy(client, opts \\ []),
    do: SproutsData.Resource.get(client, "/v1/org-chart/taxonomy", %{}, opts)

  defp billed(client, path, params, opts),
    do: post(client, path, params, opts, auto_idempotency: true)
end
