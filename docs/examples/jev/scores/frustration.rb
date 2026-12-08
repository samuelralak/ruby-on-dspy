# frozen_string_literal: true

jev = DSPyRb::LM["typesafe:jev-latest"]
read = DSPyRb::Predict[Inbox::ReadThread, lm: jev]
thread = [{ "from" => "customer", "text" => "Not happy. The jacket shrank after one wash." }]

frustration = read.call(thread:)[:frustration]

puts "probabilities #{frustration.probabilities}"
puts "position #{frustration.value}, level #{frustration.level}"
