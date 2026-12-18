if Code.ensure_loaded?(Jido.Action) do
  defmodule SproutsData.Jido.Action do
    @moduledoc """
    Base for the SproutsData Jido actions.

    ## Client resolution

    Every action needs a `SproutsData.Client`. It is taken from the first of:

      1. `context[:sprouts_data]` - a `%SproutsData.Client{}` or keyword options for `SproutsData.new/1`
      2. `context[:state][:sprouts_data][:client]` - same, stored in agent state
      3. `SproutsData.new()` - application config / `SPROUTS_API_KEY`

        Jido.Exec.run(SproutsData.Jido.Actions.Search, %{query: "..."}, %{sprouts_data: client})

    ## Results

    Each action answers `{:ok, %{<result_key> => body}}` where `body` is the decoded API answer
    (string keys). The per-action key keeps results apart when the default agent strategy
    merges them into state (e.g. `:search`, `:agent_run`).

    ## Errors and retries

    Errors are `%SproutsData.Error{}` with `retryable?: false`: the SDK has already retried
    whatever was safe, and a second attempt from `Jido.Exec` could charge twice.
    """

    @doc false
    defmacro __using__(opts) do
      {result_key, opts} = Keyword.pop!(opts, :result_key)

      opts =
        opts
        |> Keyword.put_new(:category, "sprouts_data")
        |> Keyword.update(:tags, ["sprouts_data"], &["sprouts_data" | &1])

      quote do
        use Jido.Action, unquote(opts)
        import SproutsData.Jido.Action, only: [client: 1, body: 2, reply: 2]

        @doc false
        def result_key, do: unquote(result_key)
      end
    end

    @doc "Resolves the client for an action from its context (see moduledoc)."
    @spec client(map()) :: SproutsData.Client.t()
    def client(context) do
      configured =
        Map.get(context, :sprouts_data) ||
          get_in(context, [
            Access.key(:state, %{}),
            Access.key(:sprouts_data, %{}),
            Access.key(:client)
          ])

      case configured do
        %SproutsData.Client{} = client -> client
        opts when is_list(opts) -> SproutsData.new(opts)
        nil -> SproutsData.new()
      end
    end

    @doc "Picks `keys` from validated params, dropping nils, as an API body."
    @spec body(map(), [atom()]) :: map()
    def body(params, keys) do
      params |> Map.take(keys) |> Enum.reject(fn {_, v} -> is_nil(v) end) |> Map.new()
    end

    @doc "Turns an SDK answer into an action answer under `key`."
    def reply({:ok, body}, key), do: {:ok, %{key => body}}
    def reply({:error, %SproutsData.Error{} = e}, _key), do: {:error, %{e | retryable?: false}}
  end
end
