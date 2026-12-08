# frozen_string_literal: true

module Parity
  module Cases
    # Owned bootstrapped on LABELED over two rounds, from teacher_settings' LM, its query step's own a copy of another.
    def self.owned
      taught = { lm: DSPyRb.config.lm.copy(temperature: 0.5) }
      optimizer = DSPyRb::BootstrapFewShot[metric: method(:traced), max_rounds: 2, teacher_settings: taught]

      Programs::Compiled.new(Programs::Owned.new(DSPyRb.config.lm.copy(temperature: 0.2)), optimizer)
    end

    # A predictor's own LM through a compile: DSPy's reset copies call the LM in force, and the copy gets its own back.
    STEP_LMS = [
      Case.new(
        name: "BootstrapFewShot over a step holding its own LM, from a teacher's LM in two rounds, then a call",
        gated: true,
        reference: "optimizers.bootstrap_few_shot.owned",
        program: -> { owned },
        runs: [Run.new(inputs: QUESTION)],
        script: [
          { match: "passages", fields: { reasoning: "A guess.", answer: "The Sun" }, once: true },
          { match: "passages", fields: { reasoning: "The passages say so.", answer: "The Moon" } },
          { fields: { query: "tides" } }
        ],
        controls: [
          Control.new(name: "the step's LM kept through DSPy's reset", reference: "optimizers.bootstrap_few_shot.kept"),
          Control.new(name: "the step's LM not given back", reference: "optimizers.bootstrap_few_shot.dropped")
        ]
      )
    ].freeze
  end
end
