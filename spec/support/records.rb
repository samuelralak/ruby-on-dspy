# frozen_string_literal: true

module Support
  # Records and the tools and signature using them, as DSPy's pydantic models are written in Ruby.
  module Records
    # Tools give what they took, for a spec to read.
    SEEN = Queue.new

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

    class FlightDate < DSPyRb::Types::Record
      field :day, Integer
    end

    class Fare < DSPyRb::Types::Record
      field :currency, String
      field :amount, Float
      field :refundable, DSPyRb::Types::Boolean, default: false
    end

    class Normalize < DSPyRb::Signature
      instructions "Normalize the contact."
      input :contact, Contact
      output :clean, Contact
    end

    # Its fare made with an Integer for its Float, which DSPy shows the model as pydantic dumps it: 200.0.
    class QuoteFare < DSPyRb::Tool
      desc "Quote the fare for the flight on the date."
      arg :date, FlightDate

      def call(date:)
        SEEN << date
        Fare.new(amount: date.day * 200, currency: "USD")
      end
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
