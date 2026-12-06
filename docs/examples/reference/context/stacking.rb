# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
scripted = DSPyRb::DummyLM[[{ summary: "A double charge on order 4521." }]]

DSPyRb.context(lm: scripted, on_call: ->(call) { puts "outer: #{call.model}" }) do
  DSPyRb.context(on_call: ->(call) { puts "inner: #{call.model}" }) do
    summarize.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")
  end
end
