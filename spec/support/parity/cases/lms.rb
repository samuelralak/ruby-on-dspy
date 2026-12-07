# frozen_string_literal: true

module Parity
  module Cases
    # LM options, other providers, a key from the environment, and the details of a call's cost.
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
        name: "a predictor's own options",
        reference: "predictor_config",
        program: -> { DSPyRb::Predict["question -> answer", config: { temperature: 0.3, max_tokens: 400 }] },
        runs: HAMLET,
        script: ANSWERED,
        options: { model_type: "chat" },
        controls: [Control.new(name: "its options dropped", reference: "lm_options")]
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
        name: "an Anthropic model caching its prompt",
        reference: "providers",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        model: "anthropic/claude-haiku-4-5",
        options: { prompt_cache: { mode: "auto" } },
        controls: [Control.new(name: "the prompt cache dropped", options: {})]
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
        name: "an OpenAI model through LiteLLM",
        reference: "providers",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        options: { model_type: "chat", engine: "litellm" },
        controls: [Control.new(name: "lm15 in LiteLLM's place", options: { model_type: "chat", engine: "lm15" })]
      ),
      Case.new(
        name: "an Anthropic model through LiteLLM",
        reference: "providers",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        model: "anthropic/claude-haiku-4-5",
        options: { engine: "litellm" }
      ),
      Case.new(
        name: "a Gemini model through LiteLLM",
        reference: "providers",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        model: "gemini/gemini-2.5-flash",
        options: { engine: "litellm" }
      ),
      Case.new(
        name: "a key read from the variable api_key_env names",
        reference: "instructions_none",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED,
        api_key_env: "PARITY_TASK_KEY",
        controls: [
          Control.new(name: "the provider's own key in its place", api_key_env: nil, differs: "sent other headers")
        ]
      ),
      Case.new(
        name: "a predictor call's cost details, as DSPy's history holds them",
        reference: "cost_details",
        program: -> { Programs::Priced.new },
        runs: HAMLET,
        script: ANSWERED,
        controls: [
          Control.new(name: "the cost in their place", reference: "cost_details.cost", differs: "gave other outcomes")
        ]
      )
    ].freeze
  end
end
