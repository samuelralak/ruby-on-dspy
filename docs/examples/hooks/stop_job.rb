# frozen_string_literal: true

class OverBudget < StandardError; end

summarize = DSPyRb::Predict["ticket -> summary"]
ticket = "Hi, I was charged twice for order 4521. Please refund one of the charges."
limit = 0.00001
spent = 0
refuse_over_budget = ->(_pending) { raise OverBudget, "over this job's budget" if spent >= limit }
add_cost = ->(call) { spent += call.cost || limit unless call.cache_hit }

DSPyRb.context(before_call: refuse_over_budget, on_call: add_cost) do
  summarize.call(ticket:)
  puts spent
  summarize.call(ticket:)
rescue OverBudget => e
  puts e.message
end
