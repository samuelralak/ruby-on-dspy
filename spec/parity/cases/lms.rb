# frozen_string_literal: true

module Parity
  module Cases
    # LM options, other providers, and a key from the environment.
    LMS = [
      Case.new(
        name: "LM options pass whole",
        reference: "lm_options",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        options: { model_type: "chat", temperature: 0.3, max_tokens: 400 },
        controls: [Control.new(name: "the temperature dropped", options: { model_type: "chat", max_tokens: 400 })]
      ),
      Case.new(
        name: "an Anthropic model",
        reference: "providers",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        model: "anthropic/claude-haiku-4-5",
        options: {}
      ),
      Case.new(
        name: "a Gemini model",
        reference: "providers",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        model: "gemini/gemini-2.5-flash",
        options: {}
      ),
      Case.new(
        name: "a key read from the variable api_key_env names",
        reference: "instructions_none",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        api_key_env: "PARITY_TASK_KEY",
        controls: [Control.new(name: "the provider's own key in its place", api_key_env: nil)]
      )
    ].freeze
  end
end
