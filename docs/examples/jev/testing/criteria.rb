# frozen_string_literal: true

# One question asked with its criteria and without them, side by side about the same message.
class CompareCriteria < DSPyRb::Signature
  instructions "A customer's message to an online shop's support team."

  input :message, String, desc: "The customer's message, as they wrote it"

  output :with_criteria,
         Inbox::WantsRefund,
         desc: "Does the customer ask for their money back in `inputs.message`?"

  output :without_criteria,
         DSPyRb::Types::Noul,
         desc: "Does the customer ask for their money back in `inputs.message`?"
end

jev = DSPyRb::LM["typesafe:jev-latest"]
compare = DSPyRb::Predict[CompareCriteria, lm: jev]

[
  "What's your refund policy on opened items?",
  "Do refunds go back to the original card or to store credit?",
  "Can you reverse the payment for order 1061? I ordered the wrong size."
].each do |message|
  result = compare.call(message:)

  puts "#{result[:with_criteria].probability} and #{result[:without_criteria].probability}: #{message}"
end
