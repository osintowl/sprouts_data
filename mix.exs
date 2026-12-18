defmodule SproutsData.MixProject do
  use Mix.Project

  @version "0.1.1"
  @source_url "https://github.com/osintowl/sprouts_data"

  def project do
    [
      app: :sprouts_data,
      version: @version,
      elixir: "~> 1.15",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      elixirc_paths: elixirc_paths(Mix.env()),
      name: "SproutsData",
      description:
        "Unofficial Elixir SDK for the SproutsData API (search, lookups, relationships, " <>
          "org charts, agent runs, enrichment, endpoints), with Jido actions for AI agents.",
      source_url: @source_url,
      homepage_url: @source_url,
      package: package(),
      dialyzer: [
        plt_add_apps: [:mix, :ex_unit],
        plt_local_path: "priv/plts",
        flags: [:error_handling, :extra_return, :missing_return]
      ],
      docs: docs()
    ]
  end

  def application do
    [extra_applications: [:logger, :crypto]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:req, "~> 0.5"},
      {:jason, "~> 1.4"},
      # Jido integration (SproutsData.Jido.*) compiles only when these are present.
      {:jido, "~> 2.4", optional: true},
      {:jido_action, "~> 2.4", optional: true},
      {:plug, "~> 1.16", only: :test},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["BSD-3-Clause"],
      links: %{
        "GitHub" => @source_url,
        "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md",
        "SproutsData API docs" =>
          "https://dashboard.sproutsdata.ai/docs/api-reference/introduction"
      },
      files: ~w(lib guides mix.exs README.md LICENSE CHANGELOG.md .formatter.exs)
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras: [
        "README.md": [title: "Overview"],
        "guides/getting-started.md": [],
        "guides/searching.md": [],
        "guides/companies-and-people.md": [],
        "guides/agent-runs.md": [],
        "guides/enrichment.md": [],
        "guides/lists-and-exports.md": [],
        "guides/endpoints.md": [title: "Endpoints (Tools API)"],
        "guides/errors-retries-and-billing.md": [],
        "guides/jido.md": [title: "Jido and AI agents"],
        "guides/cookbook.md": [],
        "guides/testing.md": [title: "Testing your code"],
        "CHANGELOG.md": [],
        LICENSE: [title: "License"]
      ],
      groups_for_extras: [
        Introduction: ["README.md", "guides/getting-started.md"],
        Guides: ~r{guides/(?!getting-started|cookbook|testing)},
        Recipes: ["guides/cookbook.md", "guides/testing.md"],
        About: ["CHANGELOG.md", "LICENSE"]
      ],
      groups_for_modules: [
        Client: [SproutsData, SproutsData.Client, SproutsData.Error, SproutsData.Response],
        Resources: [
          SproutsData.Search,
          SproutsData.Similar,
          SproutsData.Entities,
          SproutsData.Relationships,
          SproutsData.OrgChart,
          SproutsData.Agents,
          SproutsData.Enrichment,
          SproutsData.Lists,
          SproutsData.Exports,
          SproutsData.Exports.CSV,
          SproutsData.Credits,
          SproutsData.Usage,
          SproutsData.Feedback,
          SproutsData.Tools
        ],
        Plumbing: [
          SproutsData.HTTP,
          SproutsData.Paginator,
          SproutsData.SSE,
          SproutsData.SSE.Event
        ],
        Jido: [
          SproutsData.Jido,
          SproutsData.Jido.Action,
          SproutsData.Jido.Plugin,
          SproutsData.Jido.ResearchAgent
        ],
        "Jido Actions": ~r/SproutsData\.Jido\.Actions\./
      ]
    ]
  end
end
