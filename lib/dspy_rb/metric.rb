# frozen_string_literal: true

module DSPyRb
  # One of DSPy's own metrics, which Python builds from its description and runs: DSPyRb::Metric.semantic_f1.
  class Metric
    extend Dry::Initializer

    # What Python builds it from: the metric's name and DSPy's options for it; a refusal names the class being made.
    param :description, proc { |given, metric| described(given, metric.class) }

    # dspy/evaluate/metrics.py:285; nil leaves DSPy's default, as for each option below.
    def self.answer_exact_match(frac: nil)
      built("answer_exact_match", frac:)
    end

    # dspy/evaluate/metrics.py:320
    def self.answer_passage_match
      built("answer_passage_match")
    end

    # DSPy's SemanticF1 (dspy/evaluate/auto_evaluation.py:50).
    def self.semantic_f1(threshold: nil, decompositional: nil)
      built("semantic_f1", threshold:, decompositional:)
    end

    # DSPy's CompleteAndGrounded (dspy/evaluate/auto_evaluation.py:109).
    def self.complete_and_grounded(threshold: nil)
      built("complete_and_grounded", threshold:)
    end

    # dspy/datasets/gsm8k.py:79
    def self.gsm8k_metric
      built("gsm8k_metric")
    end

    # dspy/datasets/math.py:27-33
    def self.math_metric
      built("math_metric")
    end

    def self.built(metric, **options)
      new(Wire::Departure.taken(Wire::Metric, { name: metric, **options.compact }, "#{self}.#{metric}"))
    end

    # The description `new` takes; anything else is its builders'.
    def self.described(given, made)
      return given if given.is_a?(Wire::Metric)

      raise Error,
            "#{made}.new takes the description Python builds it from: make one with the builder named for DSPy's " \
            "metric, such as #{made}.semantic_f1"
    end

    private_class_method :built, :described

    # DSPy's score: a value, or a Prediction carrying what its judge calls spent.
    def call(example, prediction)
      Execution::Evaluation.new(description).measure(example, prediction)
    end
  end
end
