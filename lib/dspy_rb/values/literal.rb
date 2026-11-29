# frozen_string_literal: true

module DSPyRb
  module Values
    # A field type: one of the given Strings or Integers.
    class Literal < Dry::Struct
      schema schema.strict

      attribute :values,
                Wire::Types::Strict::Array.of(Wire::Types::Strict::String | Wire::Types::Strict::Integer)
                                          .constrained(min_size: 1)

      def self.[](*values)
        Wire::Departure.taken(self, { values: }, "DSPyRb::Types::Literal")
      end
    end
  end
end
