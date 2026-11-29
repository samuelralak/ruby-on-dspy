# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's EvaluationResult: its percentage, each example's prediction and score in order, and what it spent.
    class EvaluationResult < Dry::Struct
      schema schema.strict

      attribute :score, Wire::Types::Number
      attribute(:results, Wire::Types::Strict::Array.constructor { |given| results(given) })
      attribute :spend, Spend

      # Each [example, prediction, score], refused by place and kind alone, copied and frozen through; an object a
      # metric gave kept as given.
      def self.results(given)
        raise Error, "results come as an Array, not #{Error.class_of(given)}" unless given.is_a?(::Array)

        stray = given.index { !result?(_1) }

        raise Error, "results come as [DSPyRb::Example, DSPyRb::Prediction, score]: item #{stray} is not one" if stray

        Types.frozen(given)
      end

      def self.result?(result)
        result.is_a?(::Array) && result.size == 3 && result[0].is_a?(Example) && result[1].is_a?(Prediction)
      end

      private_class_method :results, :result?
    end
  end
end
