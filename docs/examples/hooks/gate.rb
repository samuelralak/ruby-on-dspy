# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
refuse = ->(_pending) { raise "over budget" }

DSPyRb.context(before_call: refuse) do
  summarize.call(ticket: "Where is my order 3310?")
rescue RuntimeError => e
  puts e.message
end
