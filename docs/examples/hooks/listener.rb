# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
print_cost = ->(call) { puts format("$%.7f", call.cost) }

DSPyRb.context(on_call: print_cost) do
  summarize.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")
end
