# frozen_string_literal: true

module Support
  # Programs streamified as their authors write them, on the stand-in provider, which streams a reply in pieces.
  module Streaming
    ANSWER = "Your refund was sent on Monday and reaches your card within five working days."
    QUERY = "refund for an order sent on Monday"

    def answering
      DSPyRb.streamify(DSPyRb::Predict["question -> answer"], stream_listeners: [DSPyRb::StreamListener["answer"]])
    end

    # A Module's query, then its ChainOfThought's answer, each listened to.
    def querying
      DSPyRb.streamify(Programs::Querying.new, stream_listeners: %w[query answer].map { DSPyRb::StreamListener[_1] })
    end

    # Its two calls, each answered by its own rule, each piece after `pause`.
    def queries(pause: 0.0)
      { query: QUERY, answer: ANSWER }.map do |name, text|
        { match: "fields `#{name}`", fields: { name => text }, pause: }
      end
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
