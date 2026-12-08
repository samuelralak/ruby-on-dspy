# frozen_string_literal: true

jev = DSPyRb::LM["typesafe:jev-latest"]
assess = DSPyRb::Predict[AssessTicket]

result = DSPyRb.context(lm: jev) do
  assess.call(ticket: "Checkout fails for every customer since this morning.")
end

puts "urgent: #{result[:urgent].value}, probability #{result[:urgent].probability}"
puts "severity: level #{result[:severity].level}, probabilities #{result[:severity].probabilities}"
puts "team: #{result[:team].value}, probabilities #{result[:team].probabilities}"
