# frozen_string_literal: true

require "json"

# part: compare
jev = DSPyRb::LM["typesafe:jev-latest"]

thread = [
  { "from" => "customer", "text" => "My card was charged twice for order 1042." },
  { "from" => "support", "text" => "Sorry! Shall we refund the second charge to your card, or keep it as credit?" },
  { "from" => "customer", "text" => "The card, please." }
]

latest = DSPyRb::Predict[Inbox::ReadMessage, lm: jev].call(message: thread.last["text"])
whole = DSPyRb::Predict[Inbox::ReadThread, lm: jev].call(thread:)

puts "The latest message alone: #{latest[:wants_refund].probability}"
puts "The whole thread: #{whole[:wants_refund].probability}"

# part: sent
puts JSON.pretty_generate(JSON.parse(whole.spend.calls.first.messages.first.text))

# part: route
card = { "amount" => "$40.00", "status" => "paid", "description" => "Card payment" }
charges = DSPyRb::Predict[Inbox::ReadCharges, lm: jev].call(charges: [card, card])

puts "The latest message alone: #{Inbox.route(latest)}"
puts "The whole thread: #{Inbox.route(whole, charges)}, charged twice #{charges[:charged_twice].probability}"
