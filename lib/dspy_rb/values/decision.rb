# frozen_string_literal: true

module DSPyRb
  module Values
    # One of DSPy's decisions, its confidence first, as DSPy dumps it (adapters/types/decision.py:18-33).
    class Decision < Model
      attribute :confidence, Wire::Types::Strict::Float
    end
  end
end
