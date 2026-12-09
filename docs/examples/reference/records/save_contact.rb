# frozen_string_literal: true

# Saves a customer's name and email.
class SaveContact < DSPyRb::Tool
  desc "Save the customer's name and email."
  arg :contact, Contact

  def call(contact:)
    "Saved #{contact.name} at #{contact.email}"
  end
end
