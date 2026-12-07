# frozen_string_literal: true

module Parity
  module Cases
    # Each kind of program under a copy of the LM in force, made by DSPy's own copy; the cache spec sees rollout_id.
    ROLLOUTS = [
      Case.new(
        name: "a Predict under a copy of the LM in force",
        reference: "rollout.predict",
        program: -> { Programs::Rollout.new(DSPyRb::Predict["question -> answer"]) },
        runs: HAMLET,
        script: ANSWERED,
        controls: [Control.new(name: "the LM not copied", reference: "instructions_none")]
      ),
      Case.new(
        name: "a ChainOfThought under a copy of the LM in force",
        reference: "rollout.chain_of_thought",
        program: -> { Programs::Rollout.new(DSPyRb::ChainOfThought["question -> answer"]) },
        runs: HAMLET,
        script: REASONED,
        controls: [Control.new(name: "the LM not copied", reference: "chain_of_thought")]
      ),
      Case.new(
        name: "a ReAct under a copy of the LM in force",
        reference: "rollout.react",
        program: -> { Programs::Rollout.new(Programs.react(Programs::GetWeather)) },
        runs: WEATHER,
        script: turns(WEATHER_CALL),
        adapter: DSPyRb::Adapter.chat,
        controls: [Control.new(name: "the LM not copied", reference: "react.raising")]
      ),
      Case.new(
        name: "a Module under a copy of the LM in force",
        reference: "rollout.program",
        program: -> { Programs::Rollout.new(Programs::TwoStep.new) },
        runs: [Run.new(inputs: QUESTION)],
        script: [
          { match: "passages", fields: { reasoning: "The passages say so.", answer: "The Moon" } },
          { fields: { query: "tides" } }
        ],
        controls: [Control.new(name: "the LM not copied", reference: "program")]
      ),
      Case.new(
        name: "a Predict under a copy of the LM caching its prompt",
        reference: "rollout.prompt_cache",
        program: -> { Programs::Rollout.new(DSPyRb::Predict["question -> answer"], prompt_cache: {}) },
        runs: HAMLET,
        script: ANSWERED,
        model: "anthropic/claude-haiku-4-5",
        options: {},
        controls: [Control.new(name: "the prompt cache dropped", reference: "rollout.predict")]
      )
    ].freeze
  end
end
