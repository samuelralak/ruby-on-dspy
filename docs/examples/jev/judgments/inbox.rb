# frozen_string_literal: true

# The support inbox's questions for Jev, each with what its answers mean, kept in one place.
module Inbox
  WantsRefund = DSPyRb::Types::Noul[
    true => "Asks us to give back money they paid",
    false => "Asks a question about our refund policy, or tells us about a problem without asking for money back"
  ]

  # A customer's message to the shop, as Jev reads it.
  class ReadMessage < DSPyRb::Signature
    instructions "A customer's message to an online shop's support team."

    input :message, String, desc: "The customer's message, as they wrote it"

    output :wants_refund, WantsRefund, desc: "Does the customer ask for their money back in `inputs.message`?"
  end
end
