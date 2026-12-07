# frozen_string_literal: true

module Support
  # Programs streamified as their authors write them, on the stand-in provider, which streams a reply in pieces.
  module Streaming
    ANSWER = "Your refund was sent on Monday and reaches your card within five working days."

    def answering
      DSPyRb.streamify(DSPyRb::Predict["question -> answer"], stream_listeners: [DSPyRb::StreamListener["answer"]])
    end

    def acting(tool = Programs::Weather.new)
      react = DSPyRb::ReAct["question -> answer", tools: [tool]]

      DSPyRb.streamify(react, stream_listeners: [DSPyRb::StreamListener[:next_thought, allow_reuse: true]])
    end

    # A ReAct's turns: a lookup, then submit once the request holds `match`, each piece after `pause`.
    def turns(match = "Sunny", pause: 0.0)
      [[match, "submit", { answer: "Sunny" }], ["", "lookup", {}]].map do |held, name, args|
        { match: held, fields: { next_thought: ANSWER, tool_calls: { tool_calls: [{ name:, args: }] } }, pause: }
      end
    end
  end
end
