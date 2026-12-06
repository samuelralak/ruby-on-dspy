# frozen_string_literal: true

module Parity
  module Cases
    # TwoStep evolved by GEPA on LABELED, its first two rows the valset, reflecting on the LM in force.
    def self.evolved
      options = { max_metric_calls: 12, reflection_minibatch_size: 4, add_format_failure_as_feedback: true }
      metric = Programs.method(:feedback)
      optimizer = DSPyRb::GEPA[metric:, reflection_lm: DSPyRb.config.lm, track_stats: true, **options]

      Programs::Compiled.new(Programs::TwoStep.new, optimizer, compiling: { valset: Programs::LABELED.first(2) })
    end

    # The program given SIMBA's rule for one row, run on two models, then each program scored on its trainset.
    def self.reflected(program, metric: Programs.method(:feedback), trainset: Programs::LABELED)
      options = { metric:, bsize: 1, num_candidates: 2, max_steps: 1, max_demos: 0 }

      Programs::Compiled.new(program, DSPyRb::SIMBA[**options], trainset:)
    end

    # As feedback scores it, with the prediction's steps and the example's history, which SIMBA shows; 0 on a raise.
    def self.noted(example, prediction)
      return 0.0 unless prediction

      score = Programs.feedback(example, prediction)

      DSPyRb::Prediction[score:, steps: prediction.steps, history: example.history]
    end

    # DSPy's instruction optimizers over a Ruby program, then a call of what they gave.
    INSTRUCTION_OPTIMIZERS = [
      Case.new(
        name: "GEPA from feedback by predictor name and a format failure, its detailed results, then a call",
        gated: true,
        reference: "optimizers.gepa",
        program: -> { evolved },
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
        name: "SIMBA's rule from its prompt model, reading the Ruby source and the reasoning passed on, then a call",
        gated: true,
        reference: "optimizers.simba",
        source: DSPyRb.const_get(:Source).text(Programs::Stepped.new),
        program: -> { reflected(Programs::Stepped.new, metric: method(:noted), trainset: Programs::TAUGHT) },
        runs: [Run.new(inputs: QUESTION)],

        # The step's row is LABELED's third, answered right in one of its two runs, so the rule's advice is asked for.
        script: [
          { match: "module_advice", fields: { module_advice: { "answer" => "Say The Moon." } } },
          { match: "Say The Moon.", fields: { answer: "The Moon" } },
          { match: "steps", fields: { answer: "The Sun" }, once: true },
          { match: "steps", fields: { answer: "No idea" } },
          { fields: { plan: "It is bright.", answer: "Light" } }
        ],
        judges: [nil],
        at_once: true,

        # Each run that raised, as SIMBA logs it (simba_utils.py:40), then its rule's scores and names given as text.
        warns: [
          *["No answer"] * 5,
          *%w[better_reward_value module_names worse_reward_value].map { "Type mismatch for field '#{_1}'" }
        ]
      ),
      Case.new(
        name: "SIMBA's rule over a Module holding a ReAct, its history among the outputs, then a call",
        gated: true,
        reference: "optimizers.simba.agent",
        source: DSPyRb.const_get(:Source).text(Programs::Agent.new),
        program: -> { reflected(Programs::Agent.new) },
        runs: [Run.new(inputs: QUESTION)],
        script: [
          { match: "module_advice", fields: { module_advice: { "agent.react" => "Say The Moon." } } },
          turn([{ name: "submit", args: { answer: "The Moon" } }], match: "Say The Moon.", native: true),
          { **turn([{ name: "submit", args: { answer: "The Sun" } }], native: true), once: true },
          turn([{ name: "submit", args: { answer: "No idea" } }], native: true)
        ],
        judges: [nil],
        at_once: true,
        warns: %w[better_reward_value module_names worse_reward_value].map { "Type mismatch for field '#{_1}'" }
      )
    ].freeze
  end
end
