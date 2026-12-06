# frozen_string_literal: true

# Replies to a customer's latest message, given the conversation so far.
class Reply < DSPyRb::Signature
  instructions "Reply to the customer's latest message."

  input :message, String
  input :history, DSPyRb::Types::History

  output :reply, String
end
