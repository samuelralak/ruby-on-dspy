# frozen_string_literal: true

require "json"

# part: budget
class OverBudget < StandardError; end

limit = 0.001
spent = 0
refuse_over_budget = ->(_pending) { raise OverBudget, "over the trials' budget" if spent >= limit }
add_cost = ->(call) { spent += call.cost || limit unless call.cache_hit }

# part: trials
jev = DSPyRb::LM["typesafe:jev-latest"]
read = DSPyRb::Predict[Inbox::ReadThread, lm: jev]
read_charges = DSPyRb::Predict[Inbox::ReadCharges, lm: jev]
trials = []

paid = ->(description) { { "amount" => "$40.00", "status" => "paid", "description" => description } }
card = paid["Card payment"]

DSPyRb.context(before_call: refuse_over_budget, on_call: add_cost) do
  [
    ["You charged me twice for order 1081, but no need to refund, keep it as credit.", [card, card]],
    ["Oh great, charged twice for order 1082. Love that for me.", [card, card]],
    ["I don't want my money back, just send the right size for order 1089.", [card]],
    ["Two $40 payments came out for order 1087. Refund one, please.", [paid["Deposit"], paid["Balance"]]],
    [
      "Order 1093 took $40 twice. Please give one back.",
      [paid["Split payment, first card"], paid["Split payment, second card"]]
    ],
    ["There are two $40 charges on order 1094. Refund one, please.", [paid["Payment 1 of 2"], paid["Payment 2 of 2"]]]
  ].each do |text, charges|
    result = read.call(thread: [{ "from" => "customer", "text" => text }])

    charges_result = read_charges.call(charges:) if Inbox.double_charge_possible?(charges)
    route = Inbox.route(result, charges_result)
    charged_twice = charges_result ? charges_result[:charged_twice].probability : "not asked"
    states = [result, charges_result].compact.map { JSON.parse(_1.spend.calls.first.messages.first.text) }

    trials << { text:, route:, model: result.spend.calls.first.response_model, states: }
    File.write("jev_trials.json", JSON.pretty_generate(trials))
    puts "#{route} (charged twice #{charged_twice}, refund #{result[:wants_refund].probability}): #{text}"
  end
rescue OverBudget => e
  puts e.message
end
