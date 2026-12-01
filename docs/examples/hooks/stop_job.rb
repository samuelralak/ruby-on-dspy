# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
ticket = "Hi, I was charged twice for order 4521. Please refund one of the charges."
limit = 0.0001
spent = 0
refuse_over_budget = ->(_pending) { raise "over this job's budget" if spent >= limit }
add_cost = ->(call) { spent += call.cost || limit unless call.cache_hit }

DSPyRb.context(before_call: refuse_over_budget, on_call: add_cost) do
  summarize.call(ticket:)
  puts spent
  summarize.call(ticket:)
rescue RuntimeError => e
  puts e.message
end
