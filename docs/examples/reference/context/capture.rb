# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
ticket = "Hi, I was charged twice for order 4521. Please refund one of the charges."
scripted = DSPyRb::DummyLM[[{ summary: "A double charge on order 4521." }]]
jobs = Thread::Queue.new
worker = Thread.new { 2.times { jobs.pop.call } }

DSPyRb.context(lm: scripted) do
  jobs << -> { puts summarize.call(ticket:).summary }
  jobs << DSPyRb.capture { puts summarize.call(ticket:).summary }
end

worker.join
