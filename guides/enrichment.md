# Enrichment

Enrichment finds contact data for records you already have:

| Field | Price per value found |
| --- | --- |
| `"EMAIL"` | $0.01 |
| `"PHONE"` | $0.09 |
| `"DOMAIN"` | see `Credits.quote/3` |
| `"LINKEDIN_URL"` | see `Credits.quote/3` |

Values that aren't found are free. With `re_enrich: false` (the default), values the
workspace already has are returned at no charge.

There are two ways in:

- **Lookups:** up to 20 records, answered in one call.
- **Jobs:** up to 10,000 records, processed in the background.

## Identifying records

| `entity` | Identify each item by |
| --- | --- |
| `"contacts"` *(default)* | `linkedin_url`, or `person_id`, or a name (`full_name`, or `first_name` + `last_name`) **plus** `company_domain` or `company_name` |
| `"accounts"` | `company_domain`, `company_name`, `linkedin_url` or `company_id` |

Person keys on accounts, or `company_id` on contacts, fail with `422`. Set `external_id`
to your own id (a CRM id, say); it's echoed back on the result row. `email_hint` helps
with ambiguous names. An item can ask for fewer `fields` than the request.

## Lookups (≤20 records)

```elixir
{:ok, answer} =
  SproutsData.Enrichment.lookup(client, %{
    fields: ["EMAIL"],
    items: [
      %{full_name: "Jane Doe", company_domain: "acme.com", external_id: "crm-42"},
      %{linkedin_url: "linkedin.com/in/john-roe", external_id: "crm-43"}
    ],
    verify_mode: "moderate",   # contacts: "skip" | "moderate" | "strict"; default: workspace setting
    wait_seconds: 15           # wait up to 20 s for answers
  })

answer["status"]; answer["complete"]; answer["values_found"]; answer["used_usd"]
answer["results"]
```

The answer reports `complete` and carries a `job_id`. If `complete` is `false` (not
everything was ready within `wait_seconds`), poll that job with `get_job/3` and read its
rows with `job_results/4`.

## Jobs (≤10,000 records)

```elixir
{:ok, %{"job_id" => job_id}} =
  SproutsData.Enrichment.create_job(
    client,
    %{fields: ["EMAIL", "PHONE"], items: items, name: "Q1 webinar leads"},
    idempotency_key: "webinar-import-2026-q1"
  )

{:ok, job} = SproutsData.Enrichment.await_job(client, job_id, timeout: :timer.minutes(30))
job["status"]   #=> "completed"
job["counts"]

rows =
  client
  |> SproutsData.Enrichment.stream_job_results(job_id, %{limit: 500})
  |> Enum.to_list()
```

> #### Give jobs a stable idempotency key {: .tip}
>
> The API **requires** an `Idempotency-Key` to create a job. If you don't pass one, the
> SDK generates one, which protects its own retries. Derive the key from your batch (a file
> hash, an import id) and a retry after a crash or deploy can't start the job twice.
> Reusing a key for a *different* job fails with `409 enrichment.idempotency_key_reused`.

Job statuses: `queued`, `running`, `cancelling`, then `completed`, `failed` or `cancelled`.

### Result rows

```elixir
%{
  "idx" => 0,                      # position in your items
  "input" => %{...},               # what you sent, including external_id
  "outcome" => "found",            # found | partial | not_found | error | cancelled | skipped | suppressed
  "fields" => %{
    "EMAIL" => %{"value" => "jane@acme.com", "status" => "found", "verified" => true},
    "PHONE" => %{"value" => nil, "status" => "unavailable", "reason" => "no_source", "verified" => false}
  },
  "values_found" => 1,
  "usd" => "0.01"
}
```

Rows are kept for 7 days after a job ends (then `410 enrichment.results_expired`).

### Manage jobs

```elixir
SproutsData.Enrichment.get_job(client, job_id)
SproutsData.Enrichment.cancel_job(client, job_id)
client |> SproutsData.Enrichment.stream_jobs(%{status: "running"}) |> Enum.to_list()
```

## Price it first

```elixir
SproutsData.Credits.quote(client, %{operation: "enrichment", fields: ["EMAIL", "PHONE"], rows: 2_000})
```

Quotes above $300 are refused. Split very large batches.

## Personal data

Enrichment returns personal contact details. Keep `external_id`s, not raw values, in
logs, and follow your own data-protection obligations (lawful basis, retention, opt-outs)
for what you store. Rows with `outcome: "suppressed"` were withheld by SproutsData (for
example, suppression lists): respect that rather than looking for the data elsewhere.
