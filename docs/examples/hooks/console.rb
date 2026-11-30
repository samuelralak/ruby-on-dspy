# frozen_string_literal: true

puts SummarizeTicketJob.perform_now("Hi, I was charged twice for order 4521. Please refund one of the charges.")

begin
  DSPyRb::Predict["ticket -> summary"].call(ticket: "Where is my order 3310?")
rescue RuntimeError => e
  puts e.message
end
