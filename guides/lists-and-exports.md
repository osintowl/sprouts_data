# Lists and exports

**Lists** are saved collections of records in your workspace, also visible in the
SproutsData dashboard. **Exports** turn search results or a list into CSV.

## Lists

```elixir
{:ok, list} = SproutsData.Lists.create(client, %{name: "Target accounts", category: "company"})
list["id"]   #=> "a2f095e8-…"

{:ok, added} =
  SproutsData.Lists.add_items(client, list["id"], [
    %{category: "company", id: "acme.com"},
    %{category: "company", id: "globex.com"}
  ])

added["added"]; added["already_present"]; added["not_found"]; added["suppressed"]
```

- `category` is any search category (`"company"`, `"person"`, `"patent"`, ...). Leave it
  out and the first items set it.
- Items are `%{category, id}`, 1-1,000 per call. For companies the id can be a domain, a
  LinkedIn page or a `company_ref`. For people, use a LinkedIn profile URL. For documents,
  use the search `id`.
- Adding an item that's already there is reported in `already_present`, not an error.

```elixir
SproutsData.Lists.list(client)                                     # all lists, with saved_items / saved_items_cap
SproutsData.Lists.items(client, list_id, %{limit: 100})            # one page
client |> SproutsData.Lists.stream_items(list_id) |> Enum.to_list() # every item
SproutsData.Lists.rename(client, list_id, "Tier 1 accounts")
SproutsData.Lists.remove_items(client, list_id, [%{category: "company", id: "globex.com"}])
SproutsData.Lists.delete(client, list_id)
```

`list/1` also reports `saved_items` and `saved_items_cap` (how many records the
workspace has saved, and its limit).

## Exports

Export a list, or any records you found by search, as CSV:

```elixir
SproutsData.Exports.export_list(client, list_id)
SproutsData.Exports.export_list(client, list_id, %{offset: 0, limit: 500})

SproutsData.Exports.export_search(client, %{
  items: Enum.map(page["results"], &%{category: &1["category"], id: &1["id"]}),
  request_id: page["meta"]["request_id"]   # ties the export to the search that found the rows
})
```

What you get back depends on the size:

| Rows | Answer |
| --- | --- |
| ≤ 1,000 | `{:ok, %SproutsData.Exports.CSV{}}`, the CSV itself |
| 1,001-50,000 | `{:ok, {:job, job}}`, a background job |
| > 50,000 | `{:error, %SproutsData.Error{code: "export.too_large"}}` |

Handle both success cases:

```elixir
csv =
  case SproutsData.Exports.export_list(client, list_id) do
    {:ok, %SproutsData.Exports.CSV{data: data, row_count: n, charged_usd: usd}} ->
      IO.puts("#{n} rows, $#{usd}")
      data

    {:ok, {:job, %{"job_id" => job_id}}} ->
      {:ok, %{"status" => "done"}} = SproutsData.Exports.await_job(client, job_id)
      {:ok, data} = SproutsData.Exports.download(client, job_id)
      data
  end

File.write!("accounts.csv", csv)
```

`%SproutsData.Exports.CSV{}` carries the billing headers: `row_count`, `skipped` (rows that
couldn't be exported), `field_tier` (`"full"` or `"free"`) and `charged_usd`.

- **Billing:** a direct CSV is charged before it's returned. A job is checked against the
  balance when it starts and charged when the file is ready. Downloading is free.
- **Job statuses:** `queued`, `running`, `done`, `failed`.
- **Files are kept 24 hours** (see the job's `expires_at`). `download/3` before then. After
  that, or before the job is `done`, it fails with `404 export.not_found`.
