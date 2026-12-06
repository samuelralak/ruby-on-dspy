# frozen_string_literal: true

class OverBudget < StandardError; end

summarize = DSPyRb::Predict["ticket -> summary"]
refuse = ->(_pending) { raise OverBudget, "over this job's budget" }
log_call = ->(call) { puts "listener: #{call.outcome}, cost #{call.cost}" }

DSPyRb.context(before_call: refuse, on_call: log_call) do
  summarize.call(ticket: "Where is my order 3310?")
rescue OverBudget => e
  puts e.message
end
