# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's Choice: one of its declared values, and the chance of each by label (adapters/types/decision.py:128-176).
    class Choice < Decision
      named_in "DSPyRb"

      attribute :value,
                (Wire::Types::Strict::String | Wire::Types::Strict::Integer | Wire::Types::Strict::Bool |
                  Wire::Types::Strict::Nil).constructor(->(value) { Types.frozen(value) })

      attribute? :probabilities,
                 Wire::Types::Strict::Hash.constructor(->(given) { Types.frozen(given.transform_keys(&:to_s)) })

      # DSPy's Choice[("billing", "..."), ...] as Choice["billing" => "...", ...]; DSPy checks its values.
      def self.[](options)
        Declaration.of("Choice", Array(options))
      end
    end
  end
end
