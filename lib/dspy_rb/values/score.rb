# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's Score: a place on a rubric, and the chance of each level (adapters/types/decision.py:82-125).
    class Score < Decision
      named_in "DSPyRb"

      attribute :value, Wire::Types::Strict::Float

      # Keyed by level, as DSPy's int keys, which JSON carries as text; read in base 10, so "010" is level 10.
      attribute? :probabilities,
                 Wire::Types::Strict::Hash.constructor(
                   ->(odds) { Types.frozen(odds.transform_keys { Integer(_1.to_s, 10) }) }
                 )

      attribute? :level, Wire::Types::Strict::Integer

      # DSPy's Score["...", "..."], its levels in order.
      def self.[](*levels)
        Declaration.of("Score", levels)
      end

      # DSPy's float(score).
      def to_f
        value
      end
    end
  end
end
