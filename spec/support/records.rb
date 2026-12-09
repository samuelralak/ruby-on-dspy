# frozen_string_literal: true

module Support
  # Records and a signature using them, as DSPy's pydantic models are written in Ruby.
  module Records
    # A contact as DSPy's model of it dumps.
    CLEAN = {
      "name" => "Ana",
      "email" => nil,
      "stars" => 4.0,
      "addresses" => [{ "city" => "Austin", "zip" => "1" }],
      "urgency" => "high"
    }.freeze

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

    class Normalize < DSPyRb::Signature
      instructions "Normalize the contact."
      input :contact, Contact
      output :clean, Contact
    end

    # A record example and a Hash one, each cleaned to CLEAN.
    def self.devset
      [
        DSPyRb::Example[contact: Contact.new(name: "Ana", stars: 4, urgency: "high"), clean: Contact.new(CLEAN)],
        DSPyRb::Example[contact: { name: "Bo", stars: 2, urgency: "low" }, clean: CLEAN]
      ].map { _1.with_inputs(:contact) }
    end
  end
end
