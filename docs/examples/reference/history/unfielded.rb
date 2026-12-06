# frozen_string_literal: true

history = DSPyRb::History[messages: [{ question: "Where is my order 3310?", reply: "It ships today." }]]

begin
  DSPyRb::Predict[Reply].call(message: "Which day will it arrive?", history:)
rescue DSPyRb::Error => e
  puts e.message
end
