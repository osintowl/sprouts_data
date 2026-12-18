defmodule SproutsData.Exports do
  @moduledoc """
  CSV exports of search results or lists.

  **Guide:** [Lists and exports](lists-and-exports.md#exports).

  | Rows | Answer |
  | --- | --- |
  | ≤ 1,000 | `{:ok, %SproutsData.Exports.CSV{}}`: the CSV itself |
  | 1,001-50,000 | `{:ok, {:job, job}}`: wait with `await_job/3`, then `download/3` |
  | > 50,000 | `{:error, %SproutsData.Error{code: "export.too_large"}}` |

      case SproutsData.Exports.export_list(client, list_id) do
        {:ok, %SproutsData.Exports.CSV{data: csv}} ->
          File.write!("list.csv", csv)

        {:ok, {:job, %{"job_id" => id}}} ->
          {:ok, %{"status" => "done"}} = SproutsData.Exports.await_job(client, id)
          {:ok, csv} = SproutsData.Exports.download(client, id)
          File.write!("list.csv", csv)
      end

  A direct CSV is charged before it's returned. A job is charged when its file is ready.
  Downloading is free, and files are kept 24 hours.
  """

  import SproutsData.Resource
  alias SproutsData.{HTTP, Response}

  defmodule CSV do
    @moduledoc "A CSV export returned in the answer, with its billing headers."
    defstruct [:data, :row_count, :skipped, :field_tier, :charged_usd, :request_id]

    @type t :: %__MODULE__{
            data: binary(),
            row_count: non_neg_integer() | nil,
            skipped: non_neg_integer() | nil,
            field_tier: String.t() | nil,
            charged_usd: String.t() | nil,
            request_id: String.t() | nil
          }
  end

  @type export_result :: {:ok, CSV.t() | {:job, map()}} | {:error, SproutsData.Error.t()}

  @doc """
  `POST /v1/search/export`. `items` are `%{category, id}` (1-50,000). Optional `request_id`
  ties the export to the search that found the rows.
  """
  @spec export_search(SproutsData.Client.t(), map() | keyword(), keyword()) :: export_result()
  def export_search(client, params, opts \\ []),
    do: export(client, "/v1/search/export", params, opts)

  @doc """
  Exports a list as CSV (`POST /v1/lists/{list_id}/export`). Params: `:offset`, `:limit`.
  With neither, it exports the whole list, newest first. See the module doc for the answer.
  """
  @spec export_list(SproutsData.Client.t(), String.t(), map() | keyword(), keyword()) ::
          export_result()
  def export_list(client, list_id, params \\ %{}, opts \\ []),
    do: export(client, "/v1/lists/#{seg(list_id)}/export", params, opts)

  @doc """
  Gets an export job (`GET /v1/exports/{job_id}`): `status` (`queued`, `running`, `done`,
  `failed`), `rows`, `skipped`, `error`, `expires_at` and `file_url` (once `done`).
  """
  @spec get_job(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def get_job(client, job_id, opts \\ []),
    do: get(client, "/v1/exports/#{seg(job_id)}", %{}, opts)

  @doc """
  Downloads a finished export's CSV as a binary (`GET /v1/exports/{job_id}/file`). Free.
  Fails with `404 export.not_found` before the job is `done`, or after the 24-hour expiry.
  """
  @spec download(SproutsData.Client.t(), String.t(), keyword()) ::
          {:ok, binary()} | {:error, SproutsData.Error.t()}
  def download(client, job_id, opts \\ []) do
    HTTP.request(
      client,
      :get,
      "/v1/exports/#{seg(job_id)}/file",
      Keyword.merge(opts, decode: :binary, accept: "text/csv")
    )
  end

  @doc """
  Polls `get_job/3` until the job is `done` or `failed`, and answers with it.
  Options as `SproutsData.Agents.await_run/3`.
  """
  @spec await_job(SproutsData.Client.t(), String.t(), keyword()) :: SproutsData.result()
  def await_job(client, job_id, opts \\ []) do
    SproutsData.Poll.until(
      fn -> get_job(client, job_id, Keyword.drop(opts, [:timeout, :interval, :on_progress])) end,
      &(&1["status"] in ["done", "failed"]),
      opts
    )
  end

  defp export(client, path, params, opts) do
    opts = Keyword.merge(opts, raw: true, decode: :binary, accept: "text/csv, application/json")

    with {:ok, %Response{} = resp} <- post(client, path, params, opts) do
      {:ok, to_result(resp)}
    end
  end

  defp to_result(%Response{status: 202, body: body}), do: {:job, decode(body)}

  defp to_result(%Response{body: body, headers: headers, request_id: rid}) do
    %CSV{
      data: body,
      row_count: int(header(headers, "x-export-row-count")),
      skipped: int(header(headers, "x-export-skipped")),
      field_tier: header(headers, "x-export-field-tier"),
      charged_usd: header(headers, "x-charged-usd"),
      request_id: rid
    }
  end

  defp decode(body) when is_binary(body), do: Jason.decode!(body)
  defp decode(body), do: body

  defp header(headers, name), do: headers |> Map.get(name, []) |> List.first()

  defp int(nil), do: nil

  defp int(s) do
    case Integer.parse(s) do
      {n, _} -> n
      :error -> nil
    end
  end
end
