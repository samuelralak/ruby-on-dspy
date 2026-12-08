# frozen_string_literal: true

jev = DSPyRb::LM["typesafe:jev-latest"]
read = DSPyRb::Predict[Inbox::ReadMessage, lm: jev]
read_charges = DSPyRb::Predict[Inbox::ReadCharges, lm: jev]

card = { "amount" => "$40.00", "status" => "paid", "description" => "Card payment" }
hold = { "amount" => "$40.00", "status" => "pending", "description" => "Authorization hold" }
refunded = card.merge("status" => "refunded")

[
  ["I was charged twice for order 1042. Please refund one of them.", [card, card]],
  ["You charged me twice for order 1047! I want my money back.", [card, hold]],
  ["I was charged twice for order 1050. Where's my refund?", [card, refunded]],
  ["The blender from order 1043 broke after a week. I want my money back.", [card]],
  ["Is it too late to send this back?", []]
].each do |message, charges|
  result = read.call(message:)

  charges_result = read_charges.call(charges:) if Inbox.double_charge_possible?(charges)
  charged_twice = charges_result ? charges_result[:charged_twice].probability : "not asked"
  refund = result[:wants_refund].probability

  puts "#{Inbox.route(result, charges_result)} (charged twice #{charged_twice}, refund #{refund}): #{message}"
end
