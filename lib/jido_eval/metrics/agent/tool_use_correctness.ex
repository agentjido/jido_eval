defmodule Jido.Eval.Metrics.Agent.ToolUseCorrectness do
  @moduledoc """
  Deterministic tool-use correctness metric for agent traces.

  The metric checks expected tool presence, forbidden tool absence, optional
  ordering constraints, and optional maximum tool-call count from the sample's
  `expectations` map.
  """

  @behaviour Jido.Eval.Metric

  alias Jido.Eval.Sample.AgentTrace

  @impl true
  def name, do: "Agent Tool Use Correctness"

  @impl true
  def description do
    "Checks whether an agent trace used required tools, avoided forbidden tools, and respected expected ordering."
  end

  @impl true
  def required_fields, do: [:task, :trace]

  @impl true
  def sample_types, do: [:agent_trace]

  @impl true
  def score_range, do: {0.0, 1.0}

  @impl true
  def evaluate(%AgentTrace{} = sample, _config, _opts) do
    with :ok <- Jido.Eval.Metric.validate_sample(sample, __MODULE__) do
      tool_names = AgentTrace.tool_names(sample)

      checks = [
        {:required_tools, &required_tools_check(tool_names, &1)},
        {:forbidden_tools, &forbidden_tools_check(tool_names, &1)},
        {:tool_order, &tool_order_check(tool_names, &1)},
        {:max_tool_calls, &max_tool_calls_check(length(AgentTrace.tool_calls(sample)), &1)}
      ]

      score_checks(checks, sample.expectations, tool_names)
    end
  end

  def evaluate(sample, _config, _opts) do
    sample_type = Jido.Eval.Metric.get_sample_type(sample)
    {:error, {:invalid_sample_type, sample_type}}
  end

  defp score_checks(checks, expectations, tool_names) do
    results =
      Enum.flat_map(checks, fn {key, check} ->
        case expectation(expectations, key) do
          :skip -> []
          :invalid -> [{:error, {:invalid_expectation, key}}]
          {:ok, value} -> [check.(value)]
        end
      end)

    case Enum.find(results, &match?({:error, _}, &1)) do
      nil -> score(results, tool_names)
      error -> error
    end
  end

  defp score([], _names), do: {:error, :no_tool_expectations}

  defp score(checks, tool_names) do
    {:ok,
     %{
       score: Enum.count(checks, & &1.passed) / length(checks),
       details: %{tool_names: tool_names, checks: checks},
       metadata: %{deterministic: true}
     }}
  end

  defp expectation(map, key) do
    case Map.fetch(map, key) do
      :error -> parse(key, Map.get(map, Atom.to_string(key)))
      {:ok, value} -> parse(key, value)
    end
  end

  defp parse(_, nil), do: :skip
  defp parse(:max_tool_calls, n) when is_integer(n) and n >= 0, do: {:ok, n}
  defp parse(:max_tool_calls, _), do: :invalid
  defp parse(_, []), do: :skip

  defp parse(_, names) when is_list(names) do
    if Enum.all?(names, &(is_binary(&1) and String.trim(&1) != "")), do: {:ok, names}, else: :invalid
  end

  defp parse(_, _), do: :invalid

  defp required_tools_check(tool_names, required_tools) do
    missing = required_tools -- tool_names
    %{name: :required_tools, passed: missing == [], expected: required_tools, missing: missing}
  end

  defp forbidden_tools_check(tool_names, forbidden_tools) do
    present = Enum.filter(forbidden_tools, &(&1 in tool_names))
    %{name: :forbidden_tools, passed: present == [], expected_absent: forbidden_tools, present: present}
  end

  defp tool_order_check(tool_names, expected_order) do
    passed = ordered_subsequence?(tool_names, expected_order)
    %{name: :tool_order, passed: passed, expected_order: expected_order}
  end

  defp max_tool_calls_check(count, max_tool_calls) do
    %{name: :max_tool_calls, passed: count <= max_tool_calls, max: max_tool_calls, count: count}
  end

  defp ordered_subsequence?(_tool_names, []), do: true
  defp ordered_subsequence?([], _expected_order), do: false

  defp ordered_subsequence?([tool | rest], [tool | expected_rest]), do: ordered_subsequence?(rest, expected_rest)
  defp ordered_subsequence?([_tool | rest], expected_order), do: ordered_subsequence?(rest, expected_order)
end
