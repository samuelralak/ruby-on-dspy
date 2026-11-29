# frozen_string_literal: true

module DSPyRb
  module Values
    # A field type: one of the given Strings or Integers.
    class Literal < Dry::Struct
      schema schema.strict

      NONE = "DSPyRb::Types::Literal needs at least one value"

      # Refused with none, saying so, however it is built.
      VALUES = Wire::Types::Strict::Array.of(Wire::Types::Strict::String | Wire::Types::Strict::Integer)
                                         .constructor { |values| values == [] ? raise(Error, NONE) : values }

      attribute :values, VALUES

      # The values as given, so a refusal names one by its place among them alone.
      def self.[](*values)
        new(values: Wire::Departure.taken(VALUES, values, "DSPyRb::Types::Literal"))
      end
    end
  end
end
