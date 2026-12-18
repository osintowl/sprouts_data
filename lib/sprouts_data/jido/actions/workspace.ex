if Code.ensure_loaded?(Jido.Action) do
  defmodule SproutsData.Jido.Actions.ListLists do
    @moduledoc "Jido action for `SproutsData.Lists.list/2`. Result key: `:lists`."

    use SproutsData.Jido.Action,
      name: "sprouts_list_lists",
      result_key: :lists,
      description: "List the workspace's saved lists.",
      tags: ["lists"],
      schema: []

    @impl true
    def run(_params, context),
      do: context |> client() |> SproutsData.Lists.list() |> reply(result_key())
  end

  defmodule SproutsData.Jido.Actions.CreateList do
    @moduledoc "Jido action for `SproutsData.Lists.create/3`. Result key: `:list`."

    use SproutsData.Jido.Action,
      name: "sprouts_create_list",
      result_key: :list,
      description: "Create a saved list.",
      tags: ["lists"],
      schema: [
        name: [type: :string, required: true, doc: "List name (1-120 chars)."],
        category: [
          type:
            {:in,
             ~w(company person patent academic_report news_article market_report trend funding_round job_opening)},
          doc: "Record kind; set by the first items if omitted."
        ]
      ]

    @impl true
    def run(params, context),
      do:
        context
        |> client()
        |> SproutsData.Lists.create(body(params, [:name, :category]))
        |> reply(result_key())
  end

  defmodule SproutsData.Jido.Actions.AddListItems do
    @moduledoc "Jido action for `SproutsData.Lists.add_items/4`. Result key: `:list_items`."

    use SproutsData.Jido.Action,
      name: "sprouts_add_list_items",
      result_key: :list_items,
      description: "Add records to a saved list.",
      tags: ["lists"],
      schema: [
        list_id: [type: :string, required: true, doc: "The list id."],
        category: [type: :string, required: true, doc: "Category of every id, e.g. \"company\"."],
        ids: [type: {:list, :string}, required: true, doc: "Record ids (1-1000)."]
      ]

    @impl true
    def run(params, context) do
      items = Enum.map(params.ids, &%{category: params.category, id: &1})

      context
      |> client()
      |> SproutsData.Lists.add_items(params.list_id, items)
      |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.ListItems do
    @moduledoc "Jido action for `SproutsData.Lists.items/4`. Result key: `:list_items`."

    use SproutsData.Jido.Action,
      name: "sprouts_list_items",
      result_key: :list_items,
      description: "Page through a saved list's items.",
      tags: ["lists"],
      schema: [
        list_id: [type: :string, required: true, doc: "The list id."],
        limit: [type: :pos_integer, default: 25, doc: "Items per page, 1-100."],
        cursor: [type: :string, doc: "next_cursor from the previous page."]
      ]

    @impl true
    def run(params, context) do
      context
      |> client()
      |> SproutsData.Lists.items(params.list_id, body(params, [:limit, :cursor]))
      |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.GetBalance do
    @moduledoc "Jido action for `SproutsData.Credits.get/2`. Result key: `:credits`."

    use SproutsData.Jido.Action,
      name: "sprouts_get_balance",
      result_key: :credits,
      description: "The workspace's remaining balance in US dollars.",
      tags: ["billing"],
      schema: []

    @impl true
    def run(_params, context),
      do: context |> client() |> SproutsData.Credits.get() |> reply(result_key())
  end

  defmodule SproutsData.Jido.Actions.QuoteCost do
    @moduledoc "Jido action for `SproutsData.Credits.quote/3`. Result key: `:quote`."

    use SproutsData.Jido.Action,
      name: "sprouts_quote_cost",
      result_key: :quote,
      description:
        "What a SproutsData call would cost, from the live price list. Free. Check before expensive calls.",
      tags: ["billing"],
      schema: [
        operation: [
          type:
            {:in,
             ~w(search search_auto similar relationships institutions lookup org_chart agent_run enrichment)},
          required: true,
          doc: "The operation to price."
        ],
        effort: [
          type: {:in, ~w(quick basic standard detailed maximum auto)},
          doc: "Required for agent_run."
        ],
        fields: [
          type: {:list, {:in, ~w(EMAIL PHONE DOMAIN LINKEDIN_URL)}},
          doc: "Enrichment only."
        ],
        rows: [type: :non_neg_integer, doc: "Rows (meaning depends on operation; default 10)."],
        start: [type: :non_neg_integer, doc: "Rows already paid for."]
      ]

    @impl true
    def run(params, context) do
      body = body(params, [:operation, :effort, :fields, :rows, :start])
      context |> client() |> SproutsData.Credits.quote(body) |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.SearchTools do
    @moduledoc "Jido action for `SproutsData.Tools.list/3`. Result key: `:tools`."

    use SproutsData.Jido.Action,
      name: "sprouts_search_endpoints",
      result_key: :tools,
      description:
        "Search the SproutsData Endpoints catalog (data tools such as meta-ad-library/ad). Free.",
      tags: ["tools"],
      schema: [
        q: [type: :string, doc: "What you need, ranked by relevance."],
        category: [type: :string, doc: "Category slug."],
        limit: [type: :pos_integer, default: 20, doc: "Max tools (1-500)."]
      ]

    @impl true
    def run(params, context),
      do:
        context
        |> client()
        |> SproutsData.Tools.list(body(params, [:q, :category, :limit]))
        |> reply(result_key())
  end

  defmodule SproutsData.Jido.Actions.GetTool do
    @moduledoc "Jido action for `SproutsData.Tools.get/3`. Result key: `:tool`."

    use SproutsData.Jido.Action,
      name: "sprouts_get_endpoint",
      result_key: :tool,
      description: "Get one endpoint's description, price and input_schema before running it.",
      tags: ["tools"],
      schema: [
        tool: [
          type: :string,
          required: true,
          doc: "Endpoint id \"area/name\", e.g. \"meta-ad-library/ad\"."
        ]
      ]

    @impl true
    def run(%{tool: tool}, context),
      do: context |> client() |> SproutsData.Tools.get(tool) |> reply(result_key())
  end

  defmodule SproutsData.Jido.Actions.RunTool do
    @moduledoc "Jido action for `SproutsData.Tools.run/4`. Result key: `:tool_run`."

    use SproutsData.Jido.Action,
      name: "sprouts_run_endpoint",
      result_key: :tool_run,
      description:
        "Run an endpoint with input matching its input_schema. Waits up to 20 s; if status is " <>
          "queued/running, poll with sprouts_get_endpoint_run. Billed per the endpoint's price.",
      tags: ["tools"],
      schema: [
        tool: [type: :string, required: true, doc: "Endpoint id \"area/name\"."],
        input: [type: :map, required: true, doc: "Input matching the endpoint's input_schema."],
        wait_seconds: [type: :integer, default: 20, doc: "Seconds to wait (server caps at 20)."]
      ]

    @impl true
    def run(params, context) do
      context
      |> client()
      |> SproutsData.Tools.run(params.tool, params.input, wait_seconds: params.wait_seconds)
      |> reply(result_key())
    end
  end

  defmodule SproutsData.Jido.Actions.GetToolRun do
    @moduledoc "Jido action for `SproutsData.Tools.get_run/3`. Result key: `:tool_run`."

    use SproutsData.Jido.Action,
      name: "sprouts_get_endpoint_run",
      result_key: :tool_run,
      description: "Get an endpoint run's status and, once succeeded, its output.",
      tags: ["tools"],
      schema: [run_id: [type: :string, required: true, doc: "The run_id."]]

    @impl true
    def run(%{run_id: id}, context),
      do: context |> client() |> SproutsData.Tools.get_run(id) |> reply(result_key())
  end
end
