# frozen_string_literal: true

module Support
  # Records, as DSPy's pydantic models are written in Ruby.
  module Records
    class Address < DSPyRb::Types::Record
      field :city, String
      field :zip, String, default: "00000"
    end

    class Contact < DSPyRb::Types::Record
      field :name, String, desc: "Full name"
      field :email, DSPyRb::Types::Optional[String], default: nil
      field :stars, Float
      field :addresses, DSPyRb::Types::List[Address], default: []
      field :urgency, DSPyRb::Types::Literal["low", "high"]
    end
  end
end
