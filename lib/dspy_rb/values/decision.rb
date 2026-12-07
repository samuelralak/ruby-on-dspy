# frozen_string_literal: true

module DSPyRb
  module Values
    # One of DSPy's decisions, its confidence first, as DSPy dumps it (adapters/types/decision.py:18-33).
    class Decision < Dry::Struct
      schema schema.strict
      include Public

      # Its hash worked out on each call, since Dry::Struct keeps one that Marshal and YAML carry to another process.
      include Dry::Equalizer(:__attributes__, inspect: false)

      transform_keys(&:to_sym)

      attribute :confidence, Wire::Types::Strict::Float

      # YAML writes it plain, as JSON carries it, so YAML.safe_load reads it back.
      def encode_with(coder)
        coder.represent_map(nil, Types.carried(self))
      end
    end
  end
end
