# frozen_string_literal: true

# The questions about the conversation and the question about the charges, in one request.
class ReadThreadAndCharges < Inbox::ReadThread
  input :charges,
        DSPyRb::Types::List[DSPyRb::Types::Dict[String, String]],
        desc: "Each charge's amount, status and description"

  output :charged_twice,
         Inbox::ChargedTwice,
         desc: "Do the charges in `inputs.charges` show the same payment taken twice?"
end

read = DSPyRb::Predict[ReadThreadAndCharges, lm: DSPyRb::LM["typesafe:jev-latest"]]
paid = ->(description) { { "amount" => "$40.00", "status" => "paid", "description" => description } }

[
  [
    "Order 1093 took $40 twice. Please give one back.",
    [paid["Split payment, first card"], paid["Split payment, second card"]]
  ],
  ["There are two $40 charges on order 1094. Refund one, please.", [paid["Payment 1 of 2"], paid["Payment 2 of 2"]]]
].each do |text, charges|
  result = read.call(thread: [{ "from" => "customer", "text" => text }], charges:)

  puts "charged twice #{result[:charged_twice].probability}: #{text}"
end
