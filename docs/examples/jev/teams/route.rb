# frozen_string_literal: true

jev = DSPyRb::LM["typesafe:jev-latest"]
read = DSPyRb::Predict[Inbox::ReadThread, lm: jev]

[
  "My parcel for order 1060 was due Monday and still isn't here.",
  "I can't sign in since I changed my email address.",
  "Does the 2-litre kettle switch off by itself when it boils?",
  "Can I get a VAT invoice for order 1061?",
  "I recruit for retail firms. Is your head of operations open to a call?",
  "Do you have a discount code for first orders?"
].each do |text|
  result = read.call(thread: [{ "from" => "customer", "text" => text }])
  fits = result[:fits_a_team].probability
  team = result[:team].value
  picked = result[:team].probabilities[team]

  puts "#{Inbox.route(result)} (fits a team #{fits}, #{team} #{picked}): #{text}"
end
