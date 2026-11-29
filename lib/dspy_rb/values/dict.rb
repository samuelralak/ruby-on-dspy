# frozen_string_literal: true

module DSPyRb
  module Values
    # A field type: a map from one type to another.
    class Dict < Dry::Struct
      schema schema.strict

      attribute :key, Wire::Types::Any
      attribute :value, Wire::Types::Any

      def self.[](key, value)
        new(key:, value:)
      end
    end
  end
end
