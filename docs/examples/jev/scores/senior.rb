# frozen_string_literal: true

jev = DSPyRb::LM["typesafe:jev-latest"]
read = DSPyRb::Predict[Inbox::ReadThread, lm: jev]

[
  "My parcel for order 1070 is two days late. Any news?",
  "Order 1070 is a week late and nobody answers my emails.",
  "Order 1070 is two weeks late. Cancel it, I'm buying elsewhere."
].each do |text|
  result = read.call(thread: [{ "from" => "customer", "text" => text }])

  puts "senior agent #{Inbox.senior_agent?(result)}: #{text}"
end
