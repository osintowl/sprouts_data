# Jido and AI agents

The SDK comes with a [Jido](https://hex.pm/packages/jido) integration, so agents (scripted
or LLM-driven) can use SproutsData as a set of tools:

- **31 actions** (`SproutsData.Jido.Actions.*`), one for each main operation, each a `Jido.Action`
- **a plugin** (`SproutsData.Jido.Plugin`) that gives an agent every action plus signal routes
- **an example agent** (`SproutsData.Jido.ResearchAgent`)
- **LLM helpers**: tool definitions (`SproutsData.Jido.tools/0`) and a tool-call runner (`run_tool/4`)

These modules compile only when `:jido` is in your dependencies.

## Actions

```elixir
ctx = %{sprouts_data: SproutsData.new()}

{:ok, %{search: page}} =
  Jido.Exec.run(
    SproutsData.Jido.Actions.Search,
    %{category: "company", query: "dental practice software", limit: 5},
    ctx
  )
```

Every action:

- validates its params before any request, so bad input is never charged
- answers `{:ok, %{result_key => body}}`, where `body` is the API answer (string keys)
- fails with `{:error, %SproutsData.Error{retryable?: false}}` (see [Retries](#retries))

| Action | Tool name | Result key | Notes |
| --- | --- | --- | --- |
| `Search` | `sprouts_search` | `:search` | `category` defaults to `"auto"` |
| `FilterValues` | `sprouts_list_filter_values` | `:filter_values` | free |
| `Similar` | `sprouts_similar_companies` | `:similar` | `anchors` are plain strings |
| `LookupCompanies` | `sprouts_lookup_companies` | `:companies` | |
| `LookupPeople` | `sprouts_lookup_people` | `:people` | LinkedIn URLs, or `names: [%{name, company}]` |
| `LookupDocuments` | `sprouts_lookup_documents` | `:documents` | `kind`: patents, trends, news, ... |
| `AskRelationships` | `sprouts_ask_relationships` | `:relationships` | |
| `FindConnections` | `sprouts_find_connections` | `:connections` | `companies` are plain strings |
| `Reach` | `sprouts_reach` | `:reach` | |
| `SharedInstitutions` | `sprouts_shared_institutions` | `:institutions` | |
| `OrgChart` | `sprouts_org_chart` | `:org_chart` | `view`: chart, departments, locations |
| `OrgChartPeople` | `sprouts_org_chart_people` | `:org_chart_people` | |
| `StartAgentRun` | `sprouts_start_agent_run` | `:agent_run` | each call starts a new paid run |
| `GetAgentRun` | `sprouts_get_agent_run` | `:agent_run` | |
| `AwaitAgentRun` | `sprouts_await_agent_run` | `:agent_run` | see [Waiting](#waiting-for-long-work) |
| `AgentRunResults` | `sprouts_agent_run_results` | `:agent_run_results` | |
| `CancelAgentRun` | `sprouts_cancel_agent_run` | `:agent_run` | |
| `Enrich` | `sprouts_enrich` | `:enrichment` | ≤20 items |
| `StartEnrichmentJob` | `sprouts_start_enrichment_job` | `:enrichment_job` | pass `idempotency_key` |
| `GetEnrichmentJob` | `sprouts_get_enrichment_job` | `:enrichment_job` | |
| `EnrichmentJobResults` | `sprouts_enrichment_job_results` | `:enrichment_results` | |
| `ListLists` | `sprouts_list_lists` | `:lists` | |
| `CreateList` | `sprouts_create_list` | `:list` | |
| `AddListItems` | `sprouts_add_list_items` | `:list_items` | |
| `ListItems` | `sprouts_list_items` | `:list_items` | |
| `GetBalance` | `sprouts_get_balance` | `:credits` | free |
| `QuoteCost` | `sprouts_quote_cost` | `:quote` | free |
| `SearchTools` | `sprouts_search_endpoints` | `:tools` | free |
| `GetTool` | `sprouts_get_endpoint` | `:tool` | free |
| `RunTool` | `sprouts_run_endpoint` | `:tool_run` | |
| `GetToolRun` | `sprouts_get_endpoint_run` | `:tool_run` | |

The result keys matter because Jido's default strategy **merges each action's result into
agent state**. With one key per kind of answer, results don't overwrite each other.
`state.search` always holds the latest search, `state.credits` the latest balance, and so on.

## Where the client comes from

An action resolves its `SproutsData.Client` from the first of:

1. `context[:sprouts_data]`: a client, or keyword options for `SproutsData.new/1`
2. `context[:state][:sprouts_data][:client]`: the same, kept in agent state
3. `SproutsData.new()`: application config or `SPROUTS_API_KEY`

**In production, use option 3**: put the key in runtime config and pass nothing. The key
then never sits in agent state, signals or LLM context.

## Agents

### The plugin

```elixir
defmodule MyApp.Prospector do
  use Jido.Agent,
    name: "prospector",
    description: "Builds prospect lists",
    plugins: [SproutsData.Jido.Plugin]
end

agent = MyApp.Prospector.new()

{agent, directives} =
  MyApp.Prospector.cmd(agent, [
    {SproutsData.Jido.Actions.Search, %{category: "company", query: "dental practice software", limit: 5}},
    {SproutsData.Jido.Actions.GetBalance, %{}}
  ])

agent.state.search["results"]
agent.state.credits["balance_usd"]
directives   #=> [] on success; a %Jido.Agent.Directive.Error{} for each failed action
```

Plugin options go in a tuple: `plugins: [{SproutsData.Jido.Plugin, %{client: [max_retries: 4]}}]`.
The plugin keeps its state under `agent.state.sprouts_data`.

### Signals

Under `Jido.AgentServer`, the plugin routes signals to actions. The prefix is
`sprouts_data.`:

| Signal | Action |
| --- | --- |
| `sprouts_data.search` | `Search` |
| `sprouts_data.filter_values` | `FilterValues` |
| `sprouts_data.similar` | `Similar` |
| `sprouts_data.lookup.companies` / `.people` / `.documents` | lookups |
| `sprouts_data.relationships.ask` / `.connections` / `.reach` / `.institutions` | relationships |
| `sprouts_data.org_chart`, `sprouts_data.org_chart.people` | org charts |
| `sprouts_data.agent_run.start` / `.get` / `.await` / `.results` / `.cancel` | agent runs |
| `sprouts_data.enrich`, `sprouts_data.enrichment_job.start` / `.get` / `.results` | enrichment |
| `sprouts_data.lists.list` / `.create` / `.add_items` / `.items` | lists |
| `sprouts_data.credits.balance` / `.quote` | billing |
| `sprouts_data.endpoints.search` / `.get` / `.run` / `.get_run` | Endpoints API |

The signal's `data` is the action's params.

### The example agent

`SproutsData.Jido.ResearchAgent` is the plugin on a plain agent. It's a reference to read,
or a starting point to copy.

## LLM tool calling

### Tool definitions

To send definitions to a model API yourself, use `tool_schemas/1`. It returns plain
JSON-encodable maps:

```elixir
SproutsData.Jido.tool_schemas(SproutsData.Jido.read_only_actions())
#=> [%{"name" => "sprouts_search",
#      "description" => "Search the SproutsData index for companies, people or documents ...",
#      "parameters" => %{"type" => "object", "properties" => %{...}, "required" => [...],
#                        "additionalProperties" => false}}, ...]
```

That's the OpenAI-style function shape. For the Anthropic Messages API, rename
`"parameters"` to `"input_schema"`. Each description says what the tool does and roughly
what it costs, which helps the model choose.

`SproutsData.Jido.tools/1` returns Jido's own tool format (`:name`, `:description`,
`:parameters_schema`, and a `:function` closure) for libraries that consume Jido tools.

### Running a model's tool call

Models send a tool name and JSON arguments with string keys. `run_tool/4` handles both:

```elixir
{:ok, result} = SproutsData.Jido.run_tool("sprouts_search", ~s({"query": "fintech in Berlin", "limit": 3}), ctx)
{:error, {:unknown_tool, "nope"}} = SproutsData.Jido.run_tool("nope", %{}, ctx)
```

Top-level keys are mapped onto the action's schema, unknown keys are ignored, and no new
atoms are created. `run_tool/4` also runs with `max_retries: 0`.

### Choosing the toolset

| Set | Contents | Use for |
| --- | --- | --- |
| `SproutsData.Jido.actions/0` | all 31 | trusted, supervised agents |
| `SproutsData.Jido.read_only_actions/0` | 20: search, lookups, relationships, org charts, reads, quotes, catalog | **autonomous agents** |

The read-only set can't start agent runs or enrichment jobs, write lists, or run
endpoints. **It can still spend money:** searches, lookups, relationships and org charts
are billed. For an unsupervised agent, also:

- give it a key with only the read scopes it needs
- watch spend with `SproutsData.Usage.metrics/2`, or check the balance between turns
- include `QuoteCost` so the model can check prices first

### With `jido_ai`

[`jido_ai`](https://hex.pm/packages/jido_ai) agents take `Jido.Action` modules as tools
directly:

```elixir
defmodule MyApp.MarketResearcher do
  use Jido.AI.Agent,
    name: "market_researcher",
    system_prompt: """
    You research companies with SproutsData. Check prices with sprouts_quote_cost
    before anything that costs more than a few cents. Show which filters a search used.
    """,
    tools: SproutsData.Jido.read_only_actions(),
    tool_timeout_ms: 60_000,
    tool_max_retries: 0
end
```

> #### Set `tool_timeout_ms` and `tool_max_retries` {: .warning}
>
> `jido_ai` defaults to a 15 s tool timeout and one retry. A SproutsData search can take
> over 10 s, and the API allows 25 s. A timed-out call may still have been charged, and
> `jido_ai` treats timeouts as retryable, so the retry could be charged again. Use
> `tool_timeout_ms: 60_000` and `tool_max_retries: 0`, and let the SDK handle retries,
> which are always safe. `jido_ai` respects `retryable?: false` on SproutsData errors.
>
> This is based on reading the `jido_ai` 2.4 source. Check it against the version you use.

`tool_context` in `use Jido.AI.Agent` must be literal data, so it can't hold a client.
Configure the key in application config (option 3 above), or pass a client per request:
`MyApp.MarketResearcher.ask(pid, question, tool_context: %{sprouts_data: client})`.

## Retries

SproutsData errors come back with `retryable?: false`. By then the SDK has already retried
everything that was safe to retry (see
[Errors, retries and billing](errors-retries-and-billing.md#retries)). A second attempt from
`Jido.Exec` or an agent framework would get a new idempotency key, and could be charged
twice or start a second run. Jido reads that flag and doesn't retry.

## Waiting for long work

`Jido.Exec` times actions out after 30 s by default, but agent runs and enrichment jobs take
minutes. `AwaitAgentRun` waits up to `wait_ms` (default 25 s). If the run hasn't finished,
it **answers successfully** with `"still_running" => true`, so an LLM can call it again.
When the run has completed, it includes the first page of results.

To wait longer in one call, raise both limits:

```elixir
Jido.Exec.run(SproutsData.Jido.Actions.AwaitAgentRun, %{run_id: id, wait_ms: 600_000}, ctx, timeout: 610_000)
```

## Writing your own actions

`use SproutsData.Jido.Action` gives you the same client resolution, result wrapping and
error handling:

```elixir
defmodule MyApp.Actions.CompanyHeadcount do
  use SproutsData.Jido.Action,
    name: "company_headcount",
    result_key: :headcount,
    description: "Headcount by department for one company domain.",
    schema: [domain: [type: :string, required: true, doc: "Company domain."]]

  @impl true
  def run(%{domain: domain}, context) do
    context
    |> client()
    |> SproutsData.OrgChart.departments(%{domain: domain})
    |> reply(result_key())
  end
end
```

`client/1`, `body/2` and `reply/2` are imported. See `SproutsData.Jido.Action`.
