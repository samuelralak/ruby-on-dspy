# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
ticket = "Hi, I was charged twice for order 4521. Please refund one of the charges."
log_call = ->(call) { puts "#{call.model} #{call.outcome}" }
refuse = ->(_pending) { raise "no model calls in this block" }

DSPyRb.context(on_call: log_call) do
  summarize.call(ticket:)
end

DSPyRb.context(before_call: refuse, on_call: log_call) do
  summarize.call(ticket:)
rescue RuntimeError => e
  puts e.message
end
