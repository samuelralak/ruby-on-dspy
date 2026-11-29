# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's EvaluationResult: its percentage, each example's prediction and score in order, and what it spent.
    class EvaluationResult < Dry::Struct
      schema schema.strict

      attribute :score, Wire::Types::Number
      attribute(:results, Wire::Types::Strict::Array.constructor { |rows| rows(rows) })
      attribute :spend, Spend

      # Each [example, prediction, score], refused by place and kind alone, copied and frozen through; an object a
      # metric gave kept as given.
      def self.rows(rows)
        raise Error, "results come as an Array, not a #{rows.class}" unless rows.is_a?(::Array)

        stray = rows.index { !row?(_1) }

        raise Error, "results come as [DSPyRb::Example, DSPyRb::Prediction, score]: item #{stray} is not one" if stray

        Types.frozen(rows)
      end

      def self.row?(row)
        row.is_a?(::Array) && row.size == 3 && row[0].is_a?(Example) && row[1].is_a?(Prediction)
      end

      private_class_method :rows, :row?
    end
  end
end
