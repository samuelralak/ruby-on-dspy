# frozen_string_literal: true

module DSPyRb
  module Values
    # One of DSPy's decisions, its confidence first, as DSPy dumps it (adapters/types/decision.py:18-33).
    class Decision < Dry::Struct
      schema schema.strict
      transform_keys(&:to_sym)

      attribute :confidence, Wire::Types::Strict::Float

      # YAML writes it plain, as JSON carries it, so YAML.safe_load reads it back.
      def encode_with(coder)
        coder.represent_map(nil, Types.carried(self))
      end
    end
  end
end
