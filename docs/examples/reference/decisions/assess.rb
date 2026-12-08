# frozen_string_literal: true

assess = DSPyRb::Predict[AssessTicket]
result = assess.call(ticket: "Checkout fails for every customer since this morning.")

puts "urgent: #{result[:urgent].value}, probability #{result[:urgent].probability}"
puts "severity: level #{result[:severity].level}, probabilities #{result[:severity].probabilities}"
puts "team: #{result[:team].value}, probabilities #{result[:team].probabilities}"
