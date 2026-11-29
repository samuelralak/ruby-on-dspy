# frozen_string_literal: true

# Copied and translated from DSPy's docs under DSPy's MIT licence, whose notice is spec/conformance/LICENSE-DSPy.

module Conformance
  module Examples
    # api/evaluation/answer_exact_match: its docstring's example (dspy/evaluate/metrics.py:302).
    class ApiAnswerExactMatch
      include Translation

      # DSPy's frac is an option of the metric in Ruby, given as it is made.
      def doc0
        example = DSPyRb::Example[answer: ["Eiffel Tower", "Louvre"]]
        pred = DSPyRb::Prediction[answer: "The Eiffel Tower"]

        show DSPyRb::Metric.answer_exact_match(frac: 1.0).call(example, pred)
        show DSPyRb::Metric.answer_exact_match(frac: 0.5).call(example, pred)
      end
    end
  end

  module Cases
    API_ANSWER_EXACT_MATCH = [
      Case.new(
        example: "api/evaluation/answer_exact_match#doc0",
        translation: Examples::ApiAnswerExactMatch,
        outcomes: ["shown"],
        given: Given.new(
          python: "from dspy.evaluate import answer_exact_match",
          because: "the API page names the function it documents, which its example calls unimported"
        )
      )
    ].freeze
  end
end
