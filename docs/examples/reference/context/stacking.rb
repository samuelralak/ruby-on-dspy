# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]

DSPyRb.context(on_call: ->(_call) { puts "outer" }) do
  DSPyRb.context(on_call: ->(_call) { puts "inner" }) do
    summarize.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")
  end
end
