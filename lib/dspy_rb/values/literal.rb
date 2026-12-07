# frozen_string_literal: true

module DSPyRb
  module Values
    # A field type: one of the given Strings or Integers.
    class Literal < Dry::Struct
      schema schema.strict

      # Its hash worked out on each call, since Dry::Struct keeps one that Marshal and YAML carry to another process.
      include Dry::Equalizer(:__attributes__, inspect: false)

      NONE = "DSPyRb::Types::Literal needs at least one value"

      # Refused with none, saying so, however it is built.
      VALUES = Wire::Types::Strict::Array.of(Wire::Types::Strict::String | Wire::Types::Strict::Integer)
                                         .constructor { |values| values == [] ? raise(Error, NONE) : values }

      attribute :values, VALUES

      # The values as given, so a refusal names one by its index alone.
      def self.[](*values)
        stray = values.index { !VALUES.member.valid?(_1) }

        raise Error, "DSPyRb::Types::Literal cannot take values[#{stray}] as given" if stray

        new(values:)
      end
    end
  end
end
