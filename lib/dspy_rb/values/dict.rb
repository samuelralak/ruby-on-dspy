# frozen_string_literal: true

module DSPyRb
  module Values
    # A field type: a map from one type to another.
    class Dict < Dry::Struct
      schema schema.strict

      # Its hash worked out on each call, since Dry::Struct keeps one that Marshal and YAML carry to another process.
      include Dry::Equalizer(:__attributes__, inspect: false)

      attribute :key, Wire::Types::Any
      attribute :value, Wire::Types::Any

      def self.[](key, value)
        new(key:, value:)
      end
    end
  end
end
