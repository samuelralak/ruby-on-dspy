# frozen_string_literal: true

module Parity
  module Cases
    # Each predictor kind and its option.
    KINDS = [
      Case.new(
        name: "a ChainOfThought with DSPy's own reasoning",
        reference: "chain_of_thought",
        program: -> { DSPyRb::ChainOfThought["question -> answer"] },
        runs: HAMLET,
        script: REASONED,
        controls: [Control.new(name: "a Predict in its place", reference: "chain_of_thought.predict")]
      ),
      Case.new(
        name: "a ChainOfThought with written reasoning",
        reference: "chain_of_thought_written",
        program: -> { DSPyRb::ChainOfThought["question -> answer", reasoning: :written] },
        runs: HAMLET,
        script: REASONED,
        controls: [
          Control.new(
            name: "DSPy's own reasoning in its place",
            reference: "chain_of_thought_written.default"
          )
        ]
      )
    ].freeze
  end
end
