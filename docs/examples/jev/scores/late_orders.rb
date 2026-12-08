# frozen_string_literal: true

LateOrder = DSPyRb::Types::Noul[
  true => "Says an order or parcel hasn't arrived when it should have",
  false => "Asks about an item, their account, a payment or a return"
]

# A conversation as the late-order queue reads it: a late order or not, and how frustrated the customer is.
class ReadLateOrder < DSPyRb::Signature
  instructions "A conversation between a customer and an online shop's support team, oldest message first."

  input :thread,
        DSPyRb::Types::List[DSPyRb::Types::Dict[String, String]],
        desc: "Each message's sender, customer or support, and its text"

  output :late_order,
         LateOrder,
         desc: "Is the customer's latest message in `inputs.thread` about an order that hasn't arrived?"

  output :frustration, Inbox::Frustration, desc: "How frustrated is the customer in `inputs.thread`?"
end

# Dropping a late order costs far more than a glance: keep anything that might be late.
MIGHT_BE_LATE = 0.1

jev = DSPyRb::LM["typesafe:jev-latest"]
read = DSPyRb::Predict[ReadLateOrder, lm: jev]

queue = [
  "My parcel for order 1070 is two days late. Any news?",
  "I can't sign in since I changed my email address.",
  "Order 1070 is two weeks late. Cancel it, I'm buying elsewhere.",
  "Does the 2-litre kettle switch off by itself when it boils?",
  "The tracking for order 1071 hasn't moved since Tuesday.",
  "Order 1070 is a week late and nobody answers my emails."
].filter_map do |text|
  result = read.call(thread: [{ "from" => "customer", "text" => text }])

  [text, result] if result[:late_order].probability >= MIGHT_BE_LATE
end

queue.sort_by { |_, result| -result[:frustration].value }.each do |text, result|
  puts "#{result[:frustration].value} (late order #{result[:late_order].probability}): #{text}"
end
