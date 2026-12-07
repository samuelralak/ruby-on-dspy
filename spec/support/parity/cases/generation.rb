# frozen_string_literal: true

module Parity
  module Cases
    PROMPTED = [Run.new(inputs: { prompt: "What is the capital of France?" })].freeze
    SAID = [{ text: "Paris." }].freeze

    # Direct LM calls: a prompt, options whole, two candidates, one beside a predictor, each cost DSPy's own.
    GENERATION = [
      Case.new(
        name: "a direct LM call with a prompt",
        reference: "generation.prompt",
        program: -> { Programs::Generating.new },
        runs: PROMPTED,
        script: SAID,
        direct: true
      ),
      Case.new(
        name: "a direct LM call with options, passed whole",
        reference: "generation.options",
        program: -> { Programs::Generating.new(options: { temperature: 0.5, max_tokens: 50, stop: ["\n\n"] }) },
        runs: PROMPTED,
        script: SAID,
        direct: true,
        controls: [Control.new(name: "an option dropped", reference: "generation.options.dropped")]
      ),
      Case.new(
        name: "a direct LM call of two candidates",
        gated: true,
        reference: "generation.candidates",
        program: -> { Programs::Generating.new(options: { n: 2 }) },
        runs: PROMPTED,
        script: SAID,
        direct: true,
        controls: [
          Control.new(name: "n dropped", reference: "generation.candidates.one", differs: "made 1 requests, not 2")
        ]
      ),
      Case.new(
        name: "a direct LM call caching its prompt",
        reference: "generation.prompt_cache",
        program: -> { Programs::Generating.new(options: { prompt_cache: { prefix: "history" } }) },
        runs: PROMPTED,
        script: SAID,
        model: "anthropic/claude-haiku-4-5",
        options: {},
        direct: true,
        controls: [Control.new(name: "the prompt cache dropped", reference: "generation.prompt")]
      ),
      Case.new(
        name: "a direct LM call inside a program, beside a predictor",
        reference: "generation.module",
        program: -> { Programs::Outlined.new(DSPyRb.config.lm) },
        runs: HAMLET,
        script: [{ match: "Outline", text: "A play of his." }, { fields: { answer: "Shakespeare" } }],
        direct: true
      )
    ].freeze
  end
end
