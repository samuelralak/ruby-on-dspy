# frozen_string_literal: true

# The person who wrote to support.
class Contact < DSPyRb::Types::Record
  field :name, String, desc: "Full name"
  field :email, DSPyRb::Types::Optional[String], default: nil
end
