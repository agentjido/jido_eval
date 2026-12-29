defmodule Jido.Eval.AgentTrace do
  @moduledoc """
  Helpers for deriving compact, auditable views from agent traces.

  Agent metrics should avoid sending entire raw traces to judge models. These
  helpers extract focused views such as tool timelines, error spans, and compact
  task summaries that can be used by deterministic metrics or structured judges.
  """

  alias Jido.Eval.AgentTrace.Span
  alias Jido.Eval.Sample.AgentTrace, as: AgentTraceSample

  @doc """
  Builds the judge view without raw inputs, span payloads, IDs or error text.
  Review free text for private data before evaluation. Filtering is best effort.
  """
  @spec compact_view(AgentTraceSample.t()) :: map()
  def compact_view(%AgentTraceSample{} = sample) do
    %{
      task: sample.task,
      expected_outcome: sample.expected_outcome,
      final_response: sample.final_response,
      tool_timeline: tool_timeline(sample),
      errors: error_timeline(sample),
      span_counts: span_counts(sample),
      rubrics: sample.rubrics
    }
    |> filter()
  end

  @doc """
  Returns a compact ordered timeline of tool calls.
  """
  @spec tool_timeline(AgentTraceSample.t()) :: [map()]
  def tool_timeline(%AgentTraceSample{} = sample) do
    sample
    |> AgentTraceSample.tool_calls()
    |> Enum.map(fn span ->
      %{
        name: span.name,
        status: span.status,
        duration_ms: span.duration_ms
      }
    end)
  end

  @doc """
  Returns failed spans in trace order.
  """
  @spec error_timeline(AgentTraceSample.t()) :: [map()]
  def error_timeline(%AgentTraceSample{trace: trace}) do
    trace
    |> Enum.filter(&Span.failed?/1)
    |> Enum.map(fn span ->
      %{
        type: span.type,
        name: span.name,
        status: span.status
      }
    end)
  end

  @doc """
  Counts spans by type.
  """
  @spec span_counts(AgentTraceSample.t()) :: %{atom() => non_neg_integer()}
  def span_counts(%AgentTraceSample{trace: trace}) do
    Enum.frequencies_by(trace, & &1.type)
  end

  # Drop an entire matching string so multi-word credentials and quoted values
  # cannot leak through a partial replacement.
  @private_key ~r/authorization|cookie|password|passwd|secret|token|api[_ -]?key|private[_ -]?key|credential|session|e[_ -]?mail|phone|address|card[_ -]?number|ssn|customer[_ -]?id/i
  @private_text ~r/\b(?:bearer|basic)\s+\S+|\b(?:sk-|gh[pousr]_|github_pat_)\S+|@[^\s@]{1,253}\.\S+|-----BEGIN .*PRIVATE KEY-----/i

  defp filter(%_{}), do: "[REDACTED]"

  defp filter(map) when is_map(map) do
    Map.new(map, fn {key, value} ->
      name = if is_atom(key), do: Atom.to_string(key), else: key

      cond do
        not is_binary(name) or private_text?(name) -> {"[REDACTED]", "[REDACTED]"}
        Regex.match?(@private_key, name) -> {key, "[REDACTED]"}
        true -> {key, filter(value)}
      end
    end)
  end

  defp filter(list) when is_list(list), do: Enum.map(list, &filter/1)
  defp filter(text) when is_binary(text), do: if(private_text?(text), do: "[REDACTED]", else: text)
  defp filter(value) when is_number(value) or is_boolean(value) or is_nil(value), do: value
  defp filter(value) when is_atom(value), do: if(private_text?(Atom.to_string(value)), do: "[REDACTED]", else: value)
  defp filter(_), do: "[REDACTED]"

  defp private_text?(text) do
    not String.valid?(text) or Regex.match?(@private_text, text) or
      (Regex.match?(@private_key, text) and String.contains?(text, [":", "="]))
  end
end
