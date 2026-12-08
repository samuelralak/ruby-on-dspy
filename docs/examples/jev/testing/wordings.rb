# frozen_string_literal: true

RevisedChargedTwice = DSPyRb::Types::Noul[
  true => "Two of the charges are one payment, taken twice",
  false => "One payment, a payment made in parts or instalments, different payments, " \
           "or a payment beside a pending hold or a declined attempt"
]

# The inbox's charges question, and the same question with the revised criteria, about the same charges.
class CompareChargeQuestions < Inbox::ReadCharges
  output :revised_charged_twice,
         RevisedChargedTwice,
         desc: "Do the charges in `inputs.charges` show the same payment taken twice?"
end

jev = DSPyRb::LM["typesafe:jev-latest"]
read = DSPyRb::Predict[Inbox::ReadThread, lm: jev]
compare = DSPyRb::Predict[CompareChargeQuestions, lm: jev]
paid = ->(description) { { "amount" => "$40.00", "status" => "paid", "description" => description } }
card = paid["Card payment"]
said = ->(text) { [{ "from" => "customer", "text" => text }] }

refund_offered = [
  { "from" => "customer", "text" => "My card was charged twice for order 1042." },
  { "from" => "support", "text" => "Sorry! Shall we refund the second charge to your card, or keep it as credit?" },
  { "from" => "customer", "text" => "The card, please." }
]

[
  [
    said["Order 1093 took $40 twice. Please give one back."],
    [paid["Split payment, first card"], paid["Split payment, second card"]]
  ],
  [
    said["There are two $40 charges on order 1094. Refund one, please."],
    [paid["Payment 1 of 2"], paid["Payment 2 of 2"]]
  ],
  [refund_offered, [card, card]]
].each do |thread, charges|
  result = read.call(thread:)
  compared = compare.call(charges:)
  revised = { charged_twice: compared[:revised_charged_twice] }
  text = thread.last["text"]

  puts "#{Inbox.route(result, compared)} at #{compared[:charged_twice].probability}, " \
       "#{Inbox.route(result, revised)} at #{revised[:charged_twice].probability}: #{text}"
end
