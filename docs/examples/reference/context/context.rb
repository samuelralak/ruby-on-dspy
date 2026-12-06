# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
ticket = "Hi, I was charged twice for order 4521. Please refund one of the charges."
scripted = DSPyRb::DummyLM[[{ summary: "A double charge on order 4521." }]]

puts DSPyRb.context(lm: scripted) { summarize.call(ticket:).summary }
puts summarize.call(ticket:).summary
