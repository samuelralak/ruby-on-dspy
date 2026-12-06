# frozen_string_literal: true

module Parity
  module Cases
    # TwoStep bootstrapped on LABELED over two rounds, from a TwoStep of its own as the teacher, on an LM of its own.
    def self.bootstrapped
      taught = { lm: DSPyRb.config.lm.copy(temperature: 0.5) }
      optimizer = DSPyRb::BootstrapFewShot[metric: method(:traced), max_rounds: 2, teacher_settings: taught]

      Programs::Compiled.new(Programs::TwoStep.new, optimizer, compiling: { teacher: Programs::TwoStep.new })
    end

    # 1 for the right answer with DSPy's trace of both of TwoStep's steps in hand, else 0.
    def self.traced(example, prediction, trace = nil)
      !trace.nil? && trace.size == 2 && example[:answer] == prediction.answer ? 1 : 0
    end

    # 1 when DSPy's trace shows each call its steps as they ended, one added by each call, else 0.
    def self.ended(_example, _prediction, trace = nil)
      trace.all? { |_, inputs, _| inputs[:steps].size == trace.size } ? 1 : 0
    end

    # DSPy's few-shot optimizers over a Ruby program, then a call of what they gave, against the same Python program's.
    FEW_SHOT_OPTIMIZERS = [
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
        program: -> { bootstrapped },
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
        name: "BootstrapFewShot over one list given to two calls and added to after each, its metric reading the trace",
        gated: true,
        reference: "optimizers.bootstrap_few_shot.looped",
        program: lambda do
          optimizer = DSPyRb::BootstrapFewShot[metric: method(:ended), max_labeled_demos: 0]

          Programs::Compiled.new(Support::Programs::Looping.new, optimizer, trainset: Programs::LABELED.first(1))
        end,
        runs: [Run.new(inputs: QUESTION)],
        script: [
          { match: "thought", fields: { thought: "The Moon pulls." } },
          { fields: { answer: "The Moon" } }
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
      ),
      Case.new(
        name: "BootstrapFewShotWithRandomSearch picking the labeled demos on the valset, then a call",
        gated: true,
        reference: "optimizers.bootstrap_few_shot_with_random_search",
        program: lambda do
          options = { metric: Programs.method(:feedback), num_candidate_programs: 1 }
          optimizer = DSPyRb::BootstrapFewShotWithRandomSearch[**options]
          compiling = { valset: Programs::LABELED.first(2), restrict: -2..0 }

          Programs::Compiled.new(Programs::TwoStep.new, optimizer, compiling:)
        end,
        runs: [Run.new(inputs: QUESTION)],

        # Right only with LABELED's second row as a demo, so the first candidate holding it wins.
        script: [
          { match: "Twice a day", fields: { answer: "Twice a day" } },
          { match: "passages", fields: { answer: "No idea" } },
          { fields: { query: "tides" } }
        ],
        at_once: true
      )
    ].freeze
  end
end
