# frozen_string_literal: true

Job = Data.define(:ticket, :limit)

jobs = [
  Job.new(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.", limit: "0.05".to_d),
  Job.new(ticket: "Where is my order 3310?", limit: "0.005".to_d)
]
summarize = DSPyRb::Predict["ticket -> summary"]

jobs.each do |job|
  budget = JobBudget.new(limit: job.limit)

  DSPyRb.context(before_call: budget.method(:reserve), on_call: budget.method(:settle)) do
    puts summarize.call(ticket: job.ticket).summary
  end

  puts format("$%.6f left", budget.left)
rescue JobBudget::Exceeded => e
  puts "Refused: #{e.message}"
end
