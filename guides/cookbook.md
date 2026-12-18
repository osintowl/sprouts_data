# Cookbook

Complete recipes that combine several routes. Company names are placeholders (`acme.com`,
`globex.com`, `initech.com`): put in your own.

## Talent flow: who moved from company A to company B

People now at B with A in their work history. In M&A diligence this shows
integration leads and relationship risk. In competitive intelligence, it shows which
functions a rival is building.

```elixir
defmodule MyApp.TalentFlow do
  @moduledoc "People currently at `to` who have `from` in their work history."

  @doc "Streams person rows. `from`/`to` are LinkedIn company URLs."
  def stream(client, from: from_li, to: to_li) do
    SproutsData.Search.stream(client, %{
      category: "person",
      filters: %{
        company: %{include: [%{value: to_li}]},
        employment_history: %{groups: [%{company: %{include: [%{value: from_li}]}}]}
      },
      limit: 100
    })
  end

  @doc "How many people moved, without fetching them (one row, cheapest mode)."
  def count(client, from: from_li, to: to_li) do
    with {:ok, page} <-
           SproutsData.Search.search(client, %{
             category: "person",
             mode: "fast",
             limit: 1,
             filters: %{
               company: %{include: [%{value: to_li}]},
               employment_history: %{groups: [%{company: %{include: [%{value: from_li}]}}]}
             }
           }) do
      {:ok, page["total_exact"] || page["total"]}
    end
  end
end
```

Get the LinkedIn company URLs from a lookup or an org chart:

```elixir
{:ok, %{"results" => [%{"matches" => [acme | _]}]}} = SproutsData.Entities.companies(client, ["acme.com"])
acme["linkedin_url"]   #=> "linkedin.com/company/acme"
```

Flows in both directions, and the net:

```elixir
a = "linkedin.com/company/acme"
b = "linkedin.com/company/globex"

{:ok, a_to_b} = MyApp.TalentFlow.count(client, from: a, to: b)
{:ok, b_to_a} = MyApp.TalentFlow.count(client, from: b, to: a)
net = a_to_b - b_to_a
```

Group the movers by department and seniority:

```elixir
client
|> MyApp.TalentFlow.stream(from: a, to: b)
|> Enum.take(1_000)
|> Enum.frequencies_by(&{&1["department"], &1["seniority"]})
|> Enum.sort_by(fn {_, n} -> -n end)
```

**Cost:** `count/2` costs $0.005. Streaming costs $0.00595 + $0.00085 a row beyond the
first 10 on each page, about $0.08 per 100 people.

> #### Caveats {: .warning}
>
> * The filter matches A **anywhere** in someone's history, not only the job right before
>   B. For direct moves, fetch each person's full history with `SproutsData.Entities.follow/3`.
> * Seniority labels are classifier output, and generous with titles like "Head of".
> * The results are personal data. Handle them under your data-protection and
>   information-barrier rules.

## Build, save and export a target account list

```elixir
{:ok, list} = SproutsData.Lists.create(client, %{name: "DACH payments, 200-5000", category: "company"})

client
|> SproutsData.Search.stream(%{
  category: "company",
  filters: %{
    industry: %{include: ["Finance"]},
    employee_count: %{gte: 200, lte: 5_000},
    geo: %{places: [%{value: "germany", level: "country"}]}
  },
  limit: 100
})
|> Stream.take(500)
|> Stream.map(&%{category: "company", id: &1["domain"]})
|> Stream.chunk_every(1_000)
|> Enum.each(&SproutsData.Lists.add_items(client, list["id"], &1))

{:ok, %SproutsData.Exports.CSV{data: csv}} = SproutsData.Exports.export_list(client, list["id"])
File.write!("dach_payments.csv", csv)
```

Exports over 1,000 rows come back as a job. See [Lists and exports](lists-and-exports.md).

## Map a competitor set and compare their headcount

```elixir
{:ok, page} = SproutsData.Similar.similar(client, %{anchors: [%{value: "acme.com"}], limit: 10})
peers = ["acme.com" | Enum.map(page["results"], & &1["domain"])]

headcount =
  peers
  |> Task.async_stream(
    fn domain ->
      {:ok, chart} = SproutsData.OrgChart.get(client, %{domain: domain})
      {domain, Map.new(chart["department_totals"], &{&1["code"], &1["count"]})}
    end,
    max_concurrency: 3,
    timeout: 60_000
  )
  |> Map.new(fn {:ok, pair} -> pair end)

# Engineering's share of each company's headcount
for {domain, depts} <- headcount do
  total = depts |> Map.values() |> Enum.sum()
  {domain, Float.round(100 * Map.get(depts, "engineering_software", 0) / max(total, 1), 1)}
end
```

Cost: $0.02 for the similar page, plus $0.01 per org chart. Keep concurrency low: the
rate limit is 60 requests a minute per endpoint.

## Run a research agent with live progress

```elixir
{:ok, %{"run_id" => run_id}} =
  SproutsData.Agents.start_run(client, %{
    query: "Mid-market logistics software vendors in the Nordics that sell to retailers",
    effort: "standard",
    criteria: ["Sells to retailers", "Headquartered in the Nordics"]
  })

# Report progress from a separate process (e.g. to a LiveView via PubSub)
Task.start(fn ->
  client
  |> SproutsData.Agents.events(run_id)
  |> Enum.each(fn event ->
    Phoenix.PubSub.broadcast(MyApp.PubSub, "run:#{run_id}", {:sprouts_event, event})
  end)
end)

{:ok, %{"status" => "completed"}} = SproutsData.Agents.await_run(client, run_id, timeout: :timer.minutes(20))
rows = client |> SproutsData.Agents.stream_results(run_id, %{limit: 100}) |> Enum.to_list()
```

## Enrich a CRM export, safely re-runnable

```elixir
items =
  "contacts.csv"
  |> File.stream!()
  |> CSV.decode!(headers: true)   # any CSV library
  |> Enum.map(fn row ->
    %{full_name: row["name"], company_domain: row["domain"], external_id: row["crm_id"]}
  end)

batch_key = "crm-enrich:" <> (:crypto.hash(:sha256, :erlang.term_to_binary(items)) |> Base.encode16() |> binary_part(0, 32))

{:ok, %{"job_id" => job_id}} =
  SproutsData.Enrichment.create_job(client, %{fields: ["EMAIL"], items: items}, idempotency_key: batch_key)

{:ok, _} = SproutsData.Enrichment.await_job(client, job_id, timeout: :timer.hours(1))

emails =
  client
  |> SproutsData.Enrichment.stream_job_results(job_id, %{limit: 500})
  |> Enum.filter(&(&1["outcome"] in ["found", "partial"]))
  |> Map.new(&{&1["input"]["external_id"], get_in(&1, ["fields", "EMAIL", "value"])})
```

The key is derived from the batch itself, so re-running the script after a crash returns
the same job instead of paying twice.

## Spend guard

Check the price, and the balance, before anything big:

```elixir
defmodule MyApp.Spend do
  @doc "Runs `fun` only if the quoted cost is under `max_usd` and the balance covers it."
  def guarded(client, quote_params, max_usd, fun) do
    with {:ok, %{"usd" => usd}} <- SproutsData.Credits.quote(client, quote_params),
         {:ok, %{"available_usd" => available}} <- SproutsData.Credits.get(client) do
      cost = to_float(usd)

      cond do
        cost > max_usd -> {:error, {:over_budget, usd}}
        cost > to_float(available) -> {:error, {:insufficient_balance, available}}
        true -> fun.()
      end
    end
  end

  # Amounts are decimal strings, which may have no decimal point ("0", "11").
  defp to_float(usd), do: usd |> Float.parse() |> elem(0)
end

MyApp.Spend.guarded(client, %{operation: "agent_run", effort: "detailed"}, 1.00, fn ->
  SproutsData.Agents.start_run(client, %{query: "...", effort: "detailed"})
end)
```

A float is enough for a guard. Use [Decimal](https://hex.pm/packages/decimal) when you add
amounts up.
