# frozen_string_literal: true

module DSPyRb
  # The types a signature's fields may name, each as the Python annotation DSPy parses.
  module Types
    ANNOTATIONS = {
      ::String => "str",
      ::Integer => "int",
      ::Float => "float"
    }.freeze

    # True or false.
    module Boolean
      def self.annotation = "bool"
    end

    # A list of one type.
    class List < Dry::Struct
      schema schema.strict
      attribute :of, Wire::Types::Any

      def self.[](of) = new(of:)

      def annotation = "list[#{Types.annotation(of)}]"
    end

    # A map from one type to another.
    class Dict < Dry::Struct
      schema schema.strict
      attribute :key, Wire::Types::Any
      attribute :value, Wire::Types::Any

      def self.[](key, value) = new(key:, value:)

      def annotation = "dict[#{Types.annotation(key)}, #{Types.annotation(value)}]"
    end

    # A type or nothing.
    class Optional < Dry::Struct
      schema schema.strict
      attribute :of, Wire::Types::Any

      def self.[](of) = new(of:)

      def annotation = "Optional[#{Types.annotation(of)}]"
    end

    # One of the given Strings or Integers.
    class Literal < Dry::Struct
      schema schema.strict
      attribute :values,
                Wire::Types::Strict::Array.of(Wire::Types::Strict::String | Wire::Types::Strict::Integer)
                                          .constrained(min_size: 1)

      def self.[](*values) = new(values:)

      def annotation = "Literal[#{values.map { JSON.generate(_1) }.join(", ")}]"
    end

    def self.annotation(type)
      ANNOTATIONS.fetch(type) do
        next type.annotation if type.respond_to?(:annotation)

        raise ArgumentError,
              "a field's type is String, Integer, Float, Types::Boolean, or a List, Dict, Optional or " \
              "Literal of those, not #{type.inspect}"
      end
    end
  end
end
