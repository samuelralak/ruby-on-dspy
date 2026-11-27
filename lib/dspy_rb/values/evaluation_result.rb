# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's EvaluationResult: its score, a percentage; each example with its prediction and score, in devset order; and
    # what the evaluate's model calls spent, those its Ruby metric or program made included.
    class EvaluationResult < Dry::Struct
      schema schema.strict

      attribute :score, Wire::Types::Number
      attribute :results, Wire::Types::Strict::Array.of(Wire::Types::Strict::Array)
      attribute :spend, Spend
    end
  end
end
