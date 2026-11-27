# frozen_string_literal: true

module Parity
  module Cases
    FRANCE = [Run.new(inputs: { question: "Capital of France?", context: ["Paris is France's capital."] })].freeze
    PARIS = [{ fields: { reasoning: "It is the capital.", answer: "Paris" } }].freeze

    # Demos on each kind under each adapter, set on the leaf as an optimizer sets them.
    DEMOS = [
      Case.new(
        name: "demos on a Predict under the chat adapter",
        reference: "demos.predict",
        program: -> { DSPyRb::Predict[Programs::QA, demos: Programs::DEMOS] },
        runs: FRANCE,
        script: PARIS,
        adapter: DSPyRb::Adapter.chat,
        controls: [
          Control.new(name: "the demos reordered", reference: "demos.reordered"),
          Control.new(name: "a demo's list joined into a text", reference: "demos.joined"),
          Control.new(name: "a demo dropped", reference: "demos.dropped")
        ]
      ),
      *[DSPyRb::Adapter.json, DSPyRb::Adapter.xml].map do |adapter|
        Case.new(
          name: "demos on a Predict under the #{adapter.kind} adapter",
          reference: "demos.predict",
          program: -> { DSPyRb::Predict[Programs::QA, demos: Programs::DEMOS] },
          runs: FRANCE,
          script: PARIS,
          adapter:
        )
      end,
      *[DSPyRb::Adapter.chat, DSPyRb::Adapter.json, DSPyRb::Adapter.xml].map do |adapter|
        Case.new(
          name: "demos on a ChainOfThought under the #{adapter.kind} adapter",
          reference: "demos.chain_of_thought",
          program: -> { DSPyRb::ChainOfThought[Programs::QA, demos: Programs::DEMOS] },
          runs: FRANCE,
          script: PARIS,
          adapter:
        )
      end
    ].freeze
  end
end
