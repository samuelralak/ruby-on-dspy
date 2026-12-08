# Contributing

Code standards are in `AGENTS.md`.

## Set up a checkout

```bash
bundle install
bundle exec rake setup               # the specs' Python environment, in tmp/environment
bundle exec rake conformance:fetch   # the conformance cases' data files, once, in tmp/conformance
```

## Check a change

`bundle exec rake` runs every suite, linter and type checker on both sides, and must exit 0 with no warning:
rspec (the parity harness included), RuboCop, pytest, ruff (with COM812 as its own step), ruff format, mypy,
pyright and stubtest. After changing a wire struct, `bundle exec rake wire` writes Python's copy of the definition.

## The parity harness

`spec/parity/` runs each case twice on a stand-in provider, its helpers in `spec/support/parity/` and
`python/tests/support/parity/`: the Ruby program through ruby-on-dspy, and the same program written by hand in Python
DSPy, its texts applied as GEPA applies them. The requests must match byte for byte, path, body and every header,
through lm15 and LiteLLM alike, with the outputs and every raw instruction. Each rule has a control that must fail,
stating how its run must differ first. Rewrite the golden bodies with `bundle exec rake parity:golden` only after a DSPy
bump; their diff is the release note.

## The conformance suite

`spec/conformance/` runs DSPy's own docs examples the same way, its helpers in `spec/support/conformance/` and
`python/tests/support/conformance/`: each docs block's code as DSPy wrote it, beside a Ruby translation of its page,
compared request by request and outcome by outcome. `bundle exec rake conformance:live` runs the cases that call a
model on real providers, with keys from the environment, under a $1 cap; it costs money, so it is never part of
`bundle exec rake`.

## Bumping DSPy

1. Pin the new version in `python/pyproject.toml` and `DSPyRb::DSPY_VERSION`, and relock.
2. Run `bundle exec rake parity:golden`, read the diff, then `bundle exec rake`.
3. Run `bundle exec rspec spec/dspy_rb/teleprompt/optimizer_spec.rb`. It checks each optimizer's options and its
   compile's against DSPy's own signatures, naming any option added, removed or renamed, newly required, given a new
   default, or taken in a way Python can't pass by name. Read DSPy's diff of `dspy/teleprompt/` for each optimizer the
   gem has, then retype, add or drop what changed, and record each new default in its struct.
4. Check each DSPy 3.5.0 and LiteLLM 1.111.0 internal the Python side reads against DSPy's upgrade guide (stubtest
   covers `python/typings/`):
   - caller_modules' innermost Predict (primitives/module.py:92-101), the same as a call is sent as when it starts,
     none for a direct call
   - a sent call's PreparedCall and the CallResult it gives (clients/execution.py:40-48,
     clients/call_result.py:90-122), the values DSPy writes its own history entry from (clients/execution.py:549-573),
     a cached result's usage empty and its cost the call's it repeats (:118-122), and the costs' details
     (clients/costs.py)
   - request.config and history_messages (_vendor/lm15/types.py:2000-2040, clients/lm15_boundary.py:160-170)
   - toDict, Reasoning, Example's base, items and input keys, and a Predict's demos, read in conversion.py and
     build.py (primitives/example.py:91-126, 198-210, 252, 330-358, adapters/types/reasoning.py:10-17,
     predict/predict.py:156)
   - Tool's reading of a function (adapters/types/tool.py:148-190), and its parsing of the model's arguments before
     the call (:192-223, 284-286), read in standins.py
   - ReAct's one Predict at `react`, its writing of the signature's text into its own, its tools table, its History,
     its termination reasons and the error text it shows the model (predict/react.py:52-137, 176, 245-251), read in
     build.py
   - DummyLM's answers: a list kept as `self.answers`, an iterator each call takes `next(answers, {"answer": "No more
     responses"})` of, and a dict's first key the last message holds (utils/dummies.py:69-89,
     clients/engines/dummy_engine.py:25-38), read in build.py and standins.py; and what its scripted answers meet,
     which the specs run: ChainOfThought's `plan` fallback (predict/chain_of_thought.py:46-53), ReAct's next_thought
     and tool_calls (predict/react.py:121-122), the implicit XMLAdapter (adapters/utils.py:24-29) and ChatAdapter's
     JSON fallback (adapters/chat_adapter.py:86-94)
   - the adapters' native tool calls (adapters/base.py:113-158, 178-240; json_adapter.py:47; utils.py:29) and the
     Responses choice (clients/backend_selection.py:76), which the tests' stand-in provider answers
   - Evaluate's options, its call's overrides, its results and its metric's name (evaluate/evaluate.py:71-229), and
     ParallelExecutor's num_threads default (utils/parallelizer.py:50), read in evaluation.py and standins.py
   - the built-in metrics' options and their modules' judges (evaluate/metrics.py:285, 320,
     evaluate/auto_evaluation.py:42-123, datasets/gsm8k.py:79), and MATH's metric reading nothing of its dataset
     (datasets/math.py:27-33), read in evaluation.py
   - the datasets' options and splits, the DataLoader's loaders and the tuples they take, and its draws on Python's
     global random (datasets/dataset.py:12-77, dataloader.py:16-200, hotpotqa.py, gsm8k.py, math.py, colors.py), read
     in data.py
   - raw and cleandoc instructions (signatures/signature.py:196, 223-225, 277-305, 359, 507; gepa_utils.py:219-221)
   - make_signature and Predict's signature (signatures/signature.py:41-52, predict/predict.py:63)
   - ChainOfThought's rationale_field_type and leaf (predict/chain_of_thought.py:37-55)
   - history settings and num_threads (dsp/utils/settings.py:15-39)
   - the history's bounds, trimmed by an unlocked check and pop (clients/base_lm.py:12-31), read in serve.py and
     __main__.py
   - named_predictors (primitives/base_module.py:24-64), mirrored in Ruby's DSPyRb::Module
   - Predict's reset clearing its LM, and reset_copy resetting each predictor, which the few-shot optimizers and
     MIPROv2's demos start from (predict/predict.py:68-72, primitives/base_module.py:148-155), wrapped in calls.py
   - the exception tree and is_retryable_lm_error (utils/exceptions.py:9-302), mirrored in lib/dspy_rb/errors.rb
5. Copy each block in `spec/fixtures/conformance/docs/` from DSPy's docs at the new tag, from the `source` it names,
   into a file named for the new version.
6. Run `bundle exec rake conformance:live` once, under its cap.
7. DSPy marks its decision types and ReAnchor experimental, and has broken them between releases. Read DSPy's diff of
   `dspy/experimental/`, `adapters/decision.py`, `adapters/decision_state.py`, `adapters/types/decision.py`,
   `teleprompt/reanchor/` and `_vendor/lm15/providers/typesafe.py`, and its release notes for "experimental". The
   saved files in `spec/fixtures/saved/` must still load; a bump that changes these makes a minor release whose
   CHANGELOG says what changed and what to do.

## Commits

Conventional Commits, `type(scope): summary`, with a title of 50 characters or fewer, prefix included. A body, when
there is one, is a few short bullets. Commit only the paths you changed.

## Issues and pull requests

Open an issue at https://github.com/samuelralak/ruby-on-dspy/issues with what you ran, what you expected and what
happened, and the output of `bundle exec ruby-on-dspy doctor`. A pull request names the issue it closes, keeps to one
concern, and passes `bundle exec rake`.
