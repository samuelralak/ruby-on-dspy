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
      ),
      Case.new(
        name: "MIPROv2 with its budgets set by hand, reading the program's Ruby source, then a call",
        gated: true,
        reference: "optimizers.mipro_v2",
        source: DSPyRb.const_get(:Source).text(Programs::TwoStep.new),
        program: lambda do
          optimizer = DSPyRb::MIPROv2[metric: Programs.method(:feedback), auto: nil, num_candidates: 3]
          compiling = { valset: Programs::LABELED.first(2), num_trials: 1, minibatch: false }

          Programs::Compiled.new(Programs::TwoStep.new, optimizer, compiling:)
        end,
        runs: [Run.new(inputs: QUESTION)],
        script: [
          { match: "proposed_instruction", fields: { proposed_instruction: "Search for tides." } },
          { match: "The Moon's pull", fields: { reasoning: "The passages say so.", answer: "The Moon" } },
          { match: "Search for tides.", fields: { query: "tides" } }
        ],
        judges: [nil],
        at_once: true,

        # What DSPy logs as MIPROv2's proposer passes inputs its signature lacks (propose/grounded_proposer.py:231).
        warns: ["Input contains fields not in signature."] * 12,
        controls: [
          Control.new(
            name: "the program-aware proposer off",
            reference: "optimizers.mipro_v2.unaware",
            differs: "made 26 requests, not 38",
            warns: ["Input contains fields not in signature."] * 6
          )
        ]
      ),
      Case.new(
        name: "BootstrapFewShotWithOptuna picking each predictor's bootstrapped demo in a trial, then a call",
        gated: true,
        reference: "optimizers.bootstrap_few_shot_with_optuna",
        program: lambda do
          # One bootstrapped demo a predictor, so optuna's unseeded sampler has one to pick (teleprompt_optuna.py:54).
          options = { metric: Programs.method(:feedback), max_labeled_demos: 0, num_candidate_programs: 1 }
          optimizer = DSPyRb::BootstrapFewShotWithOptuna[**options]

          Programs::Compiled.new(Programs::TwoStep.new, optimizer, compiling: { max_demos: 1 })
        end,
        runs: [Run.new(inputs: QUESTION)],
        script: [
          { match: "passages", fields: { reasoning: "The passages say so.", answer: "The Moon" } },
          { fields: { query: "tides" } }
        ],
        at_once: true
      )
    ].freeze
  end
end
