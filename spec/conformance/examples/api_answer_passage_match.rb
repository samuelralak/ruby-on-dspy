# frozen_string_literal: true

# Copied and translated from DSPy's docs under DSPy's MIT licence, whose notice is spec/conformance/LICENSE-DSPy.

module Conformance
  module Examples
    # api/evaluation/answer_passage_match: its docstring's example (dspy/evaluate/metrics.py:334).
    class ApiAnswerPassageMatch
      include Translation

      def doc0
        example = DSPyRb::Example[answer: "Eiffel Tower"]
        pred = DSPyRb::Prediction[context: ["The Eiffel Tower is in Paris.", "..."]]

        show DSPyRb::Metric.answer_passage_match.call(example, pred)
      end
    end
  end

  module Cases
    API_ANSWER_PASSAGE_MATCH = [
      Case.new(
        example: "api/evaluation/answer_passage_match#doc0",
        translation: Examples::ApiAnswerPassageMatch,
        outcomes: ["shown"],
        given: Given.new(
          python: "from dspy.evaluate import answer_passage_match",
          because: "the API page names the function it documents, which its example calls unimported"
        )
      )
    ].freeze
  end
end
