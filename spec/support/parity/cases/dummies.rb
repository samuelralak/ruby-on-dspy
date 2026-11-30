# frozen_string_literal: true

module Parity
  module Cases
    # The question and context of the first demo, which a DummyLM following examples replays.
    ITALY = [Run.new(inputs: { question: "Capital of Italy?", context: ["Rome is Italy's capital."] })].freeze

    # A query, then a ChainOfThought's answer, which DSPy asks for as `plan` (dspy/predict/chain_of_thought.py:46-53).
    TWO_STEPS = [{ query: "tides" }, { plan: "The passages say so.", answer: "The Moon" }].freeze

    # Each capital's answer, by its question's text.
    BY_QUESTION = Programs::CAPITALS.to_h { [_1[:question], { answer: _1[:answer] }] }.freeze

    # DSPy's own DummyLM on both sides, compared by outcomes, since neither sends a request: a list in one run, as each
    # side's list starts with its LM, answers by text, a demo replayed, reasoning and its own adapter, a direct call
    # under the adapter in force, and an evaluate.
    DUMMIES = [
      Case.new(
        name: "a DummyLM's list, used in order across a program's calls",
        reference: "program",
        program: -> { Programs::TwoStep.new },
        runs: [Run.new(inputs: QUESTION)],
        answers: TWO_STEPS,
        options: {},
        controls: [
          Control.new(name: "the answers reversed", answers: TWO_STEPS.reverse, differs: "raised AdapterParseError")
        ]
      ),
      Case.new(
        name: "a DummyLM's answers by text, under the JSON adapter",
        reference: "instructions_none",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: [
          Run.new(inputs: { question: "Who wrote Hamlet?" }),
          Run.new(inputs: { question: "Who painted Guernica?" })
        ],
        answers: { "Hamlet" => { answer: "Shakespeare" }, "Guernica" => { answer: "Picasso" } },
        options: {},
        adapter: DSPyRb::Adapter.json
      ),
      Case.new(
        name: "a DummyLM replaying the demo its input matches",
        reference: "demos.predict",
        program: -> { DSPyRb::Predict[Programs::QA, demos: Programs::DEMOS] },
        runs: ITALY,
        answers: [{ answer: "Paris" }],
        options: { follow_examples: true },
        adapter: DSPyRb::Adapter.chat,
        controls: [Control.new(name: "follow_examples dropped", options: {}, differs: OTHER)]
      ),
      Case.new(
        name: "a DummyLM's reasoning on a direct call, its answer formatted by its own adapter",
        reference: "generation.prompt",
        program: -> { Programs::Generating.new },
        runs: PROMPTED,
        answers: [{ answer: "Paris" }],
        options: { reasoning: true, adapter: DSPyRb::Adapter.json },
        direct: true,
        controls: [
          Control.new(name: "reasoning dropped", options: { adapter: DSPyRb::Adapter.json }, differs: OTHER),
          Control.new(name: "its adapter dropped", options: { reasoning: true }, differs: OTHER)
        ]
      ),
      Case.new(
        name: "a DummyLM's direct call, its answer formatted by the JSON adapter in force",
        reference: "generation.prompt",
        program: -> { Programs::Generating.new },
        runs: PROMPTED,
        answers: [{ answer: "Paris" }],
        options: {},
        adapter: DSPyRb::Adapter.json,
        direct: true,
        controls: [Control.new(name: "the adapter dropped", adapter: nil, differs: OTHER)]
      ),
      evaluated(
        name: "a DummyLM's answers by text, evaluated on 4 threads",
        reference: "evaluate.dummy",
        program: lambda do
          exact = ->(example, prediction) { example[:answer] == prediction.answer }
          evaluate = DSPyRb::Evaluate[devset: Programs::CAPITALS, metric: exact, num_threads: 4]

          Programs::Evaluated.new(DSPyRb::Predict["question -> answer"], evaluate)
        end,
        answers: BY_QUESTION,
        options: {}
      )
    ].freeze
  end
end
