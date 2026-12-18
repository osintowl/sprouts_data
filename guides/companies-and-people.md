# Companies and people

Once you know *who* you're interested in, three groups of routes go deeper:

- **Lookups** (`SproutsData.Entities`) fetch full records.
- **Relationships** (`SproutsData.Relationships`) show who knows whom.
- **Org charts** (`SproutsData.OrgChart`) show how a company is staffed.

## Lookups

```elixir
{:ok, page} = SproutsData.Entities.companies(client, ["acme.com", "globex.com"])

for %{"found" => true, "matches" => [company | _]} <- page["results"] do
  company
end
```

Pass a bare list of values, or a body with `by`:

```elixir
SproutsData.Entities.companies(client, %{ids: ["Acme"], by: "name"})
SproutsData.Entities.people(client, %{ids: ["linkedin.com/in/jane-doe"], by: "li_url"})
SproutsData.Entities.people(client, %{ids: [%{name: "Jane Doe", company: "acme.com"}], by: "name"})
```

| `by` | Reads each value as | Max values |
| --- | --- | --- |
| `"auto"` *(default)* | whatever it looks like | 50 |
| `"id"` | an id from this API | 1,000 |
| `"domain"` | a domain (companies only) | 50 |
| `"li_url"` | a LinkedIn URL | 50 |
| `"name"` | a name (people: `%{name, company}`) | 50 |

The answer has one entry per value sent, hits before misses:

```elixir
%{
  "id" => "acme.com",      # the value as sent
  "found" => true,
  "matched_by" => "domain",
  "matches" => [%{...}],     # records, each with "match" => "exact" | "contains" | "fuzzy"
  "total" => 1
}
```

**Price:** $0.01 per value found, however many records it shows. Values your workspace
unlocked in the last 90 days are free, and misses are free.

### Documents

Patents, trends, academic reports, news, market reports, funding rounds and job openings
use the same shape:

```elixir
SproutsData.Entities.patents(client, ["US-2024123456-A1"])
SproutsData.Entities.lookup(client, :fundings, %{ids: ["..."], by: "id"})
SproutsData.Entities.kinds()
#=> [:academic_reports, :companies, :fundings, :job_openings, :market_reports, :news, :patents, :people, :trends]
```

### From a search row: `follow/3`

Search row ids aren't always lookup ids. In particular, **a person row's `id` returns
`found: false` from `people/3`**, because people are looked up by LinkedIn URL. Use the
row's `lookup_ref`:

```elixir
{:ok, page} = SproutsData.Search.search(client, %{category: "person", query: "head of engineering at Acme", limit: 1})
{:ok, record} = SproutsData.Entities.follow(client, hd(page["results"]))
```

## Relationships

### People connected between two companies

```elixir
{:ok, page} =
  SproutsData.Relationships.connections(client, %{
    companies: [%{value: "acme.com"}, %{value: "globex.com"}],
    connection_basis: "overlapping",   # or "shared"
    institution_type: "employment",    # or "education"; omit for both
    limit: 10
  })
```

- `"overlapping"`: they were at the same employer or school **at the same time**.
- `"shared"`: they were at the same place, at any time.

Each company can be narrowed: `%{value: "acme.com", people: %{department: ["Engineering"], seniority: ["Director"]}}`.

To go through specific institutions instead, set `relation: "via_institution"` and pass
`institutions: [%{value: "Stanford University", kind: "school"}]`.

### Who one person can reach

```elixir
SproutsData.Relationships.reach(client, %{
  person: %{li_url: "linkedin.com/in/jane-doe"},
  target_company: %{value: "globex.com"},
  people: %{seniority: ["VP", "C-Suite"]},
  limit: 10
})
```

### Shared institutions

The employers and schools two companies' people have in common ($0.02 flat):

```elixir
SproutsData.Relationships.institutions(client, %{
  companies: [%{value: "acme.com"}, %{value: "globex.com"}],
  min_people_per_side: 3
})
```

`institutions_lookup/3` suggests institutions for a partly typed name (for autocomplete):
`%{query: "Stanf", kind: "school"}`.

### Asking in words

```elixir
SproutsData.Relationships.ask(client, %{query: "Who at Acme used to work at Initech?"})
```

`ask/3` needs to resolve a company on each side. If it can't, it fails with
`422 relationship.anchor_not_found` (not charged) rather than answering a broader
question than you asked. Plain company names work best. For "who at X used to work at Y",
a person search with an `employment_history` filter is more dependable. See the
[cookbook](cookbook.md#talent-flow-who-moved-from-company-a-to-company-b).

Relationship pages cost $0.02 up to 10 rows, then $0.01 per 10 rows, and page the same
way as search (`stream_connections/3`, `stream_reach/3`, `stream_ask/3`).

## Org charts

Identify the company with **exactly one** of `domain`, `linkedin_url` or `company_ref`:

```elixir
{:ok, chart} =
  SproutsData.OrgChart.get(client, %{domain: "acme.com", metrics: ["new_joiners", "job_openings"]})
```

An answer, abbreviated (the numbers are illustrative):

```elixir
%{
  "company" => %{"name" => "acme", "domain" => "acme.com",
                 "linkedin_url" => "linkedin.com/company/acme", "company_ref" => "d1_…"},
  "total" => 8_000,
  "coverage" => %{"employee_count" => 10_000, "profiles" => 8_000, "low" => false},
  "department_totals" => [%{"code" => "engineering_software", "label" => "Engineering / Software", "count" => 1_900}, ...],
  "seniority_totals" => [%{"code" => "vp", "label" => "VP", "count" => 160}, ...],
  "cells" => [
    %{"department" => %{"code" => "consulting_professional_services", ...},
      "seniority" => %{"code" => "director_head", "label" => "Director / Head"},
      "count" => 12, "new_joiners" => 1, "job_openings" => 0},
    ...
  ],
  "subdepartments" => [...],
  "new_joiners_total" => 250,
  "job_openings_total" => 310,
  "data_version" => "gtm_staging_2026_11_26",
  "jobs_data_version" => "job_openings_2026_09_01"
}
```

`coverage` is worth showing users: `profiles / employee_count` is the share of the company
the chart reflects (80% here).

### Other views

```elixir
SproutsData.OrgChart.departments(client, %{domain: "acme.com"})   # with sub-departments
SproutsData.OrgChart.locations(client, %{domain: "acme.com"})     # by country and place
```

### The people in a cell

```elixir
client
|> SproutsData.OrgChart.stream_people(%{
  domain: "acme.com",
  cell: %{department: "engineering_software", seniority: "vp"},
  limit: 100
})
|> Enum.take(50)
```

A cell takes `department`, `seniority` and/or `subdepartment` codes. Use `"unknown"` for
people with no value on that axis.

### Filters

All four routes take `filters`. Values within a filter are OR'd; separate filters are AND'd:

```elixir
SproutsData.OrgChart.get(client, %{
  domain: "acme.com",
  filters: %{
    seniorities: ["vp", "c_suite"],
    departments: ["data_analytics_ai"],
    query: %{text: "platform", field: "title"}
  }
})
```

The codes come from the taxonomy (free):

```elixir
{:ok, tax} = SproutsData.OrgChart.taxonomy(client)
tax["departments"]; tax["seniorities"]; tax["subdepartments"]
# seniority codes include: c_suite vp director_head manager ic entry in_training unknown
```

`include_suspects: true` adds profiles the index suspects are stale or misattributed.
They're left out by default.

**Price:** $0.01 for each call that finds something. Org-chart answers don't include
`meta.charged_usd`, so use `SproutsData.Usage.history/2` to see what they cost.
