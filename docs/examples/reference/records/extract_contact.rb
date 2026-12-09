# frozen_string_literal: true

# Finds who wrote a support message.
class ExtractContact < DSPyRb::Signature
  instructions "Find the person who wrote this support message."

  input :message, String

  output :contact, Contact
end
