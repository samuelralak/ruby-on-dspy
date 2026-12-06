# frozen_string_literal: true

reply = DSPyRb::Predict[Reply]
history = DSPyRb::History[messages: [{ message: "Where is my order 3310?", reply: "It ships today." }]]

result = reply.call(message: "Which day will it arrive?", history:)

p result.spend.calls.first.messages.map(&:role)
