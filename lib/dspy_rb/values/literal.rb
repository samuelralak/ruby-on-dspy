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

      # A value's place as a refusal says it: first to ninth in words, then in figures.
      PLACES = %w[first second third fourth fifth sixth seventh eighth ninth].freeze

      attribute :values, VALUES

      # The values as given, so a refusal names one by its place among them alone.
      def self.[](*values)
        stray = values.index { !VALUES.member.valid?(_1) }

        raise Error, "DSPyRb::Types::Literal cannot take its #{place(stray + 1)} value as given" if stray

        new(values:)
      end

      def self.place(number)
        return PLACES[number - 1] if number <= PLACES.size

        suffix = (11..13).cover?(number % 100) ? "th" : { 1 => "st", 2 => "nd", 3 => "rd" }.fetch(number % 10, "th")

        "#{number}#{suffix}"
      end

      private_class_method :place
    end
  end
end
