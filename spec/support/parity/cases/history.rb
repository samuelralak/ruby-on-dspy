# frozen_string_literal: true

module Parity
  module Cases
    # Two earlier exchanges, then the customer's latest message.
    THREAD = [
      { message: "Where is my order?", reply: "It ships today." },
      { message: "Which day will it arrive?", reply: "Friday." }
    ].freeze

    def self.thread(messages)
      [Run.new(inputs: { message: "Can it come sooner?", thread: DSPyRb::History[messages:] })]
    end

    # A History as a Predict's turns, a ChainOfThought's with and without reasoning, and data to a ReAct.
    HISTORY = [
      Case.new(
        name: "a History as turns",
        reference: "history",
        program: -> { DSPyRb::Predict[Support::Programs::Conversation] },
        runs: thread(THREAD),
        controls: [Control.new(name: "an entry with no reply", runs: thread([THREAD[0], THREAD[1].except(:reply)]))]
      ),
      Case.new(
        name: "a History as a ChainOfThought's turns, an entry's reasoning as its plan",
        reference: "history.chain_of_thought",
        program: -> { DSPyRb::ChainOfThought[Support::Programs::Conversation] },
        runs: thread([{ **THREAD[0], reasoning: "It left the warehouse today." }, THREAD[1]])
      ),
      Case.new(
        name: "a History given to a ReAct, as data",
        reference: "history.react",
        program: -> { Programs.react(Programs::GetWeather, signature: Support::Programs::Conversation) },
        runs: thread(THREAD),
        script: [turn([{ name: "submit", args: { reply: "No." } }], native: true)]
      )
    ].freeze
  end
end
