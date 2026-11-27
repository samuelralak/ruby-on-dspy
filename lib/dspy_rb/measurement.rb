# frozen_string_literal: true

module DSPyRb
  # A call of one of DSPy's metrics, made in Python: DSPyRb::Metric.semantic_f1.call(example, prediction).
  module Measurement
    # DSPy's score: a value, or a Prediction carrying what its judge calls spent.
    def call(example, prediction)
      Execution::Evaluation.new(self).measure(example, prediction)
    end
  end
end
