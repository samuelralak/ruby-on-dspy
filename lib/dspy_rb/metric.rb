# frozen_string_literal: true

module DSPyRb
  # One of DSPy's own metrics, which Python builds from its description and runs: DSPyRb::Metric.semantic_f1.
  class Metric
    extend Dry::Initializer

    # A subclass of no name, as a refusal names it.
    UNNAMED = "an unnamed metric"

    # What Python builds it from: the metric's name and DSPy's options for it; a refusal names the class being made.
    param :description, proc { |given, metric| described(given, metric.class) }

    # DSPy's own, by its name and options (dspy/evaluate/metrics.py:285); nil leaves DSPy's default.
    def self.answer_exact_match(frac: nil)
      built("answer_exact_match", frac:)
    end

    # DSPy's own, by its name (dspy/evaluate/metrics.py:320).
    def self.answer_passage_match
      built("answer_passage_match")
    end

    # DSPy's SemanticF1, by its options (dspy/evaluate/auto_evaluation.py:50); nil leaves DSPy's default.
    def self.semantic_f1(threshold: nil, decompositional: nil)
      built("semantic_f1", threshold:, decompositional:)
    end

    # DSPy's CompleteAndGrounded, by its options (dspy/evaluate/auto_evaluation.py:109); nil leaves DSPy's default.
    def self.complete_and_grounded(threshold: nil)
      built("complete_and_grounded", threshold:)
    end

    # DSPy's own, by its name (dspy/datasets/gsm8k.py:79).
    def self.gsm8k_metric
      built("gsm8k_metric")
    end

    # MATH's own metric (dspy/datasets/math.py:27-33).
    def self.math_metric
      built("math_metric")
    end

    def self.built(metric, **options)
      new(Wire::Departure.taken(Wire::Metric, { name: metric, **options.compact }, "#{name || UNNAMED}.#{metric}"))
    end

    # The description `new` takes; anything else is its builders'.
    def self.described(given, made)
      return given if given.is_a?(Wire::Metric)

      builder = made.name ? "#{made.name}.semantic_f1" : "its .semantic_f1"
      builders = "the builder named for DSPy's metric, such as #{builder}"

      raise Error, "#{made.name || UNNAMED}.new takes the description Python builds it from: make one with #{builders}"
    end

    private_class_method :built, :described

    # DSPy's score: a value, or a Prediction carrying what its judge calls spent.
    def call(example, prediction)
      Execution::Evaluation.new(description).measure(example, prediction)
    end
  end
end
