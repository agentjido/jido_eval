# Jido Eval

> [!IMPORTANT]
> **This standalone package is planned for deprecation.** [Tune](https://github.com/agentjido/tune) is the successor for new evaluation work.
>
> Check that Tune covers your workflow before changing dependencies.

[![Hex.pm](https://img.shields.io/hexpm/v/jido_eval.svg)](https://hex.pm/packages/jido_eval)
[![Hex Docs](https://img.shields.io/badge/hex-docs-lightgreen.svg)](https://hexdocs.pm/jido_eval/)
[![CI](https://github.com/agentjido/jido_eval/actions/workflows/ci.yml/badge.svg)](https://github.com/agentjido/jido_eval/actions/workflows/ci.yml)
[![License](https://img.shields.io/hexpm/l/jido_eval.svg)](https://github.com/agentjido/jido_eval/blob/main/LICENSE)
[![Website](https://img.shields.io/badge/website-jido.run-0f172a.svg)](https://jido.run)
[![Ecosystem](https://img.shields.io/badge/ecosystem-jido.run-0ea5e9.svg)](https://jido.run/ecosystem)
[![Discord](https://img.shields.io/badge/discord-join-5865F2.svg?logo=discord&logoColor=white)](https://jido.run/discord)

Jido Eval is an Elixir package for evaluating LLM applications in the Jido ecosystem. The current core is a
Ragas-like harness for dataset-based evaluation with structured judge calls through [`req_llm`](https://hex.pm/packages/req_llm)
and model metadata from [`llm_db`](https://hex.pm/packages/llm_db).

Jido Eval also evaluates saved agent traces. Use the same steps for both types of evaluation.
Load samples, run metrics, preserve per-metric judge metadata, and return an auditable `Jido.Eval.Result`.

## Jido v3 compatibility

Jido Eval is a separate evaluation package. Consolidated Jido v3 owns Actions,
Flows, Agents, Signals, and AI execution. Jido Eval owns datasets, metrics,
judge calls, and evaluation results. It does not require a Jido runtime.

Use `req_llm ~> 1.30` and `zoi ~> 0.19.0` with both packages. Pass application
outputs into evaluation samples. Agent execution, trace conversion, and automatic
feedback into `jido_evolve` need application code; this package has no built-in
adapter for those tasks. The existing evaluation API remains the same.

These dependency updates are local changes for the next release. Test this
checkout with consolidated Jido before use. The installation example below
does not prove that an existing published release has these updates.

## Installation

Add `jido_eval` to your dependencies:

```elixir
def deps do
  [
    {:jido_eval, "~> 1.0"}
  ]
end
```

Then fetch dependencies:

```bash
mix deps.get
```

Jido Eval does not currently ship an Igniter installer because the package has no required config files, migrations, or
scaffolding side effects. Add provider keys through `req_llm` configuration or environment variables.

## Quick Start

```elixir
alias Jido.Eval
alias Jido.Eval.Dataset.InMemory
alias Jido.Eval.Sample.SingleTurn

samples = [
  %SingleTurn{
    user_input: "What is the capital of France?",
    retrieved_contexts: ["France's capital is Paris."],
    response: "Paris is the capital of France."
  }
]

{:ok, dataset} = InMemory.new(samples)

{:ok, result} =
  Eval.evaluate(dataset,
    metrics: [:faithfulness, :context_precision],
    judge_model: "openai:gpt-4o",
    judge_opts: [temperature: 0.0]
  )

result.summary_stats
```

`llm:` and `llm_opts:` remain accepted compatibility aliases, but new code should use `judge_model:` and
`judge_opts:`.

## Built-In Metrics

- `:faithfulness` extracts factual statements from a response and checks whether each statement is supported by the
  retrieved contexts.
- `:context_precision` checks whether retrieved contexts are relevant to the input and computes average precision over
  relevant context positions.

These two metrics use structured `req_llm` object calls so result details include schema-validated booleans,
reasoning, judge-call summaries, usage, finish reason, provider metadata, latency, and cache-hit state.

## Saved agent traces

Use a saved trace to check tool use locally. Load a JSONL dataset with
`Jido.Eval.Dataset.JSONL.new(path, :agent_trace)` or create an in-memory dataset.

```elixir
sample = Jido.Eval.Sample.AgentTrace.new!(%{
  task: "Resolve a refund request",
  expected_outcome: %{refunded: true},
  final_response: "I verified the order and issued the refund.",
  trace: [
    %{type: :tool_call, name: "lookup_order", status: :ok},
    %{type: :tool_call, name: "issue_refund", status: :ok}
  ],
  expectations: %{
    required_tools: ["lookup_order", "issue_refund"],
    tool_order: ["lookup_order", "issue_refund"],
    forbidden_tools: ["cancel_order"],
    max_tool_calls: 2
  }
})

{:ok, dataset} = Jido.Eval.Dataset.InMemory.new([sample])
{:ok, result} = Jido.Eval.evaluate(dataset, metrics: [:agent_tool_use_correctness])
```

To evaluate task success, add `:agent_task_success` to the metric list and
configure a judge model. The judge uses the task, expected outcome, final
response, tool timeline, failure statuses, span counts and rubrics.

### Scoring tool use

Each configured check has equal weight. For example, if a required tool is missing
and the call limit passes, the score is 0.5. If the missing tool is the only
check, the score is 0.0. Empty lists do not count. A limit of zero forbids all
tool calls, including unnamed calls. Use lists of nonblank tool names and a
nonnegative integer limit. The metric returns an error for invalid values or
when there are no checks to score.

### Data sent to the judge

The task judge omits sample inputs, span IDs, tool arguments, tool results,
error messages, tags and metadata. The prompt and the returned compact view
use the same filtered data. The filter masks common credential fields and
recognizable credentials and email addresses in text.

Review the task, tool names, expected outcome, final response and rubrics
before sending them to a model. Filtering cannot identify all private text.
The original samples and JSONL files retain their raw data. Use only
`:agent_tool_use_correctness` for local scoring without a judge call.

## Model Specs

Pass judge models using `req_llm` model specs:

```elixir
"openai:gpt-4o"
"anthropic:claude-3-5-sonnet-20241022"
LLMDB.model!("openai:gpt-4o")
```

Jido Eval deliberately passes model specs through to `req_llm` and `llm_db` directly instead of maintaining a parallel
model map layer.

## Live Evals

Live evals are excluded from the default test suite. To run them, create a local `.env` with provider keys:

```bash
OPENAI_API_KEY=...
ANTHROPIC_API_KEY=...
```

Then run:

```bash
mix test --include live_eval
```

## Development

```bash
mix setup
mix test
mix quality
mix docs
```

`mix quality` runs the Jido package quality gate: formatting, strict compile, Credo, Dialyzer, and MixDoctor.

## License

Apache-2.0. See `LICENSE`.
