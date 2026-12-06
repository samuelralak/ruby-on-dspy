# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
ticket = "Hi, I was charged twice for order 4521. Please refund one of the charges."
jobs = Queue.new

worker = Thread.new do
  while (job = jobs.pop)
    job.call
  end
end

DSPyRb.context(on_call: ->(call) { puts "The listener saw a call to #{call.model}" }) do
  jobs << -> { summarize.call(ticket:) }
  jobs << DSPyRb.capture { summarize.call(ticket:) }
end

jobs << nil
worker.join
