defmodule SproutsData.Poll do
  @moduledoc false
  # Polling loop shared by the await_* helpers.

  alias SproutsData.Error

  @spec until((-> {:ok, map()} | {:error, Error.t()}), (map() -> boolean()), keyword()) ::
          {:ok, map()} | {:error, Error.t()}
  def until(fetch, done?, opts) do
    timeout = Keyword.get(opts, :timeout, :timer.minutes(10))
    interval = Keyword.get(opts, :interval, 3_000)
    on_progress = Keyword.get(opts, :on_progress, fn _ -> :ok end)
    deadline = System.monotonic_time(:millisecond) + timeout

    loop(fetch, done?, on_progress, interval, deadline)
  end

  defp loop(fetch, done?, on_progress, interval, deadline) do
    with {:ok, resource} <- fetch.() do
      on_progress.(resource)
      remaining = deadline - System.monotonic_time(:millisecond)

      cond do
        done?.(resource) ->
          {:ok, resource}

        remaining <= 0 ->
          {:error,
           Error.sdk("sdk.timeout", "gave up waiting; last status #{inspect(resource["status"])}",
             body: resource
           )}

        true ->
          Process.sleep(min(interval, remaining))
          loop(fetch, done?, on_progress, interval, deadline)
      end
    end
  end
end
