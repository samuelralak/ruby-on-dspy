# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
result = summarize.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")

DSPyRb.inspect_history(result)
