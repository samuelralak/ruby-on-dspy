# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]

result = summarize.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")
call = result.spend.calls.first

puts "#{call.model}: #{call.usage.prompt_tokens} + #{call.usage.completion_tokens} tokens, cost #{call.cost}"
puts "unrecorded: #{result.spend.unrecorded}, running: #{result.spend.running}"
