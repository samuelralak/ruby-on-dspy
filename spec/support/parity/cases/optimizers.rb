# frozen_string_literal: true

module Parity
  module Cases
    # DSPy's optimizers over a Ruby program, then a call of what they gave, against the same Python program's.
    OPTIMIZERS = [
      Case.new(
        name: "LabeledFewShot over two predictors, then a call of what it gave",
        gated: true,
        reference: "optimizers.labeled_few_shot",
        program: -> { Programs::Compiled.new(Programs::TwoStep.new, DSPyRb::LabeledFewShot[k: 2]) },
        runs: [Run.new(inputs: QUESTION)],
        script: [
          { match: "passages", fields: { reasoning: "The passages say so.", answer: "The Moon" } },
          { fields: { query: "tides" } }
        ],
        controls: [
          Control.new(name: "the first two rows taken, not drawn", reference: "optimizers.labeled_few_shot.first"),
          Control.new(name: "no demos drawn", reference: "optimizers.labeled_few_shot.none")
        ]
      )
    ].freeze
  end
end
