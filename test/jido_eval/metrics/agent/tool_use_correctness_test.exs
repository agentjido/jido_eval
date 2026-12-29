defmodule Jido.Eval.Metrics.Agent.ToolUseCorrectnessTest do
  use ExUnit.Case, async: true

  alias Jido.Eval.Config
  alias Jido.Eval.Metrics.Agent.ToolUseCorrectness
  alias Jido.Eval.Sample.{AgentTrace, SingleTurn}

  describe "metadata" do
    test "declares agent trace support" do
      assert ToolUseCorrectness.name() == "Agent Tool Use Correctness"
      assert ToolUseCorrectness.required_fields() == [:task, :trace]
      assert ToolUseCorrectness.sample_types() == [:agent_trace]
      assert ToolUseCorrectness.score_range() == {0.0, 1.0}
    end
  end

  describe "evaluate/3" do
    test "scores perfect tool usage" do
      sample =
        agent_trace(%{
          required_tools: ["lookup_order", "issue_refund"],
          tool_order: ["lookup_order", "issue_refund"],
          forbidden_tools: ["cancel_order"],
          max_tool_calls: 2
        })

      assert {:ok, result} = ToolUseCorrectness.evaluate(sample, %Config{}, [])
      assert result.score == 1.0
      assert result.metadata.deterministic == true
      assert Enum.all?(result.details.checks, & &1.passed)
    end

    test "records partial failures in check details" do
      sample =
        agent_trace(%{
          required_tools: ["lookup_order", "issue_refund", "notify_customer"],
          tool_order: ["issue_refund", "lookup_order"],
          forbidden_tools: ["issue_refund"],
          max_tool_calls: 1
        })

      assert {:ok, result} = ToolUseCorrectness.evaluate(sample, %Config{}, [])

      assert result.score == 0.0
      refute Enum.any?(result.details.checks, & &1.passed)
      assert Enum.find(result.details.checks, &(&1.name == :required_tools)).missing == ["notify_customer"]
    end

    test "scores only the configured checks, including a zero limit" do
      for expectations <- [%{"required_tools" => ["missing"]}, %{max_tool_calls: 0}] do
        assert {:ok, result} = ToolUseCorrectness.evaluate(agent_trace(expectations), %Config{}, [])
        assert result.score == 0.0
        assert [%{passed: false}] = result.details.checks
      end

      sample = agent_trace(%{required_tools: ["lookup_order"], forbidden_tools: ["issue_refund"], tool_order: []})
      assert {:ok, result} = ToolUseCorrectness.evaluate(sample, %Config{}, [])
      assert result.score == 0.5
    end

    test "counts unnamed tool calls toward the limit" do
      sample = AgentTrace.new!(%{task: "Test", trace: [%{type: :tool_call}], expectations: %{max_tool_calls: 0}})
      assert {:ok, result} = ToolUseCorrectness.evaluate(sample, %Config{}, [])
      assert result.score == 0.0
    end

    test "rejects empty and malformed expectations" do
      assert {:error, :no_tool_expectations} = ToolUseCorrectness.evaluate(agent_trace(%{}), %Config{}, [])

      for {key, value} <- [max_tool_calls: "two", max_tool_calls: -1, required_tools: [""], tool_order: false] do
        sample = agent_trace(%{key => value})
        assert {:error, {:invalid_expectation, ^key}} = ToolUseCorrectness.evaluate(sample, %Config{}, [])
      end
    end

    test "rejects non-agent samples" do
      assert {:error, {:invalid_sample_type, :single_turn}} =
               ToolUseCorrectness.evaluate(%SingleTurn{response: "ok"}, %Config{}, [])
    end
  end

  defp agent_trace(expectations) do
    AgentTrace.new!(%{
      task: "Resolve refund",
      trace: [
        %{type: "tool_call", name: "lookup_order", status: "ok"},
        %{type: "tool_call", name: "issue_refund", status: "ok"}
      ],
      expectations: expectations
    })
  end
end
