# frozen_string_literal: true

module DSPyRb
  module Values
    # A field type: a type or nothing.
    class Optional < Dry::Struct
      schema schema.strict

      # Its hash worked out on each call, since Dry::Struct keeps one that Marshal and YAML carry to another process.
      include Dry::Equalizer(:__attributes__, inspect: false)

      attribute :of, Wire::Types::Any

      def self.[](of)
        new(of:)
      end
    end
  end
end
