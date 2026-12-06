# frozen_string_literal: true

class OverBudget < StandardError; end

summarize = DSPyRb::Predict["ticket -> summary"]
refuse = ->(pending) { raise OverBudget, "no budget left for a call to #{pending.model}" }

DSPyRb.context(before_call: refuse) do
  summarize.call(ticket: "Where is my order 3310?")
rescue OverBudget => e
  puts e.message
end
