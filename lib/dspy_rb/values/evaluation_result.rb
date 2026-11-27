# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's EvaluationResult: its percentage, each example's prediction and score in order, and what it spent.
    class EvaluationResult < Dry::Struct
      schema schema.strict

      attribute :score, Wire::Types::Number
      attribute :results, Wire::Types::Strict::Array.of(Wire::Types::Strict::Array)
      attribute :spend, Spend
    end
  end
end
