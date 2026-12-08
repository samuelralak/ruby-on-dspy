# frozen_string_literal: true

jev = DSPyRb::LM["typesafe:jev-latest"]
read = DSPyRb::Predict[Inbox::ReadMessage, lm: jev]

[
  "I was charged twice for order 1042. Please refund the second charge.",
  "What's your refund policy on opened items?",
  "The blender broke after a week. I want my money back.",
  "The replacement arrived today and works perfectly, thanks!"
].each do |message|
  keyword_found = message.match?(/refund/i)
  result = read.call(message:)

  puts "keyword #{keyword_found}, Jev #{result[:wants_refund].probability}: #{message}"
end
