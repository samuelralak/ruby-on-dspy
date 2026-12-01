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
      ),
      Case.new(
        name: "BootstrapFewShot from a teacher, two rounds and a metric reading the trace, then a call",
        gated: true,
        reference: "optimizers.bootstrap_few_shot",
        program: -> { Programs.bootstrapped },
        runs: [Run.new(inputs: QUESTION)],
        script: [
          { match: "passages", fields: { reasoning: "A guess.", answer: "The Sun" }, once: true },
          { match: "passages", fields: { reasoning: "The passages say so.", answer: "The Moon" } },
          { fields: { query: "tides" } }
        ],
        controls: [
          Control.new(name: "no trace given to the metric", reference: "optimizers.bootstrap_few_shot.untraced"),
          Control.new(
            name: "the teacher marked compiled, given no demos",
            reference: "optimizers.bootstrap_few_shot.marked"
          )
        ]
      ),
      Case.new(
        name: "GEPA from feedback by predictor name and a format failure, its detailed results, then a call",
        gated: true,
        reference: "optimizers.gepa",
        program: -> { Programs.evolved },
        runs: [Run.new(inputs: QUESTION)],
        script: [
          { match: "current_instruction", fields: { new_instruction: "Search for tides." } },
          { match: "sky made of", text: "No fields here." },
          { match: "Search for tides.", fields: { query: "tides" } },
          { match: "The Moon's pull", fields: { reasoning: "The passages say so.", answer: "The Moon" } }
        ],
        judges: [nil],
        at_once: true,
        controls: [Control.new(name: "another seed", reference: "optimizers.gepa.seeded")]
      )
    ].freeze
  end
end
