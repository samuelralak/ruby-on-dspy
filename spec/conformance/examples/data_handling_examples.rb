# frozen_string_literal: true

# Copied and translated from DSPy's docs under DSPy's MIT licence, whose notice is spec/conformance/LICENSE-DSPy.

module Conformance
  module Examples
    # deep-dive/data-handling/examples: making Examples, marking their inputs, and reading them.
    class DataHandlingExamples
      include Translation

      attr_reader :article_summary

      def block0
        @qa_pair = DSPyRb::Example[question: "This is a question?", answer: "This is an answer."]

        show @qa_pair, @qa_pair.question, @qa_pair.answer
      end

      def block1
        show @qa_pair.with_inputs(:question)
        show @qa_pair.with_inputs(:question, :answer)
      end

      def block2
        article_summary = DSPyRb::Example[article: "This is an article.", summary: "This is a summary."]
                          .with_inputs(:article)
        input_key_only = article_summary.inputs
        non_input_key_only = article_summary.labels

        show "Example object with Input fields only:", input_key_only
        show "Example object with Non-Input fields only:", non_input_key_only
      end

      def block3
        @article_summary = DSPyRb::Example[
          context: "This is an article.",
          question: "This is a question?",
          answer: "This is an answer.",
          rationale: "This is a rationale."
        ].with_inputs(:context, :question)

        show "Example object without answer & rationale keys:", article_summary.without(:answer, :rationale)
      end

      # An Example is a value in Ruby, so a field set is a copy.
      def block4
        @article_summary = article_summary.copy(context: "new context")
      end

      def block5
        article_summary.items.each { |name, value| show "#{name} = #{value}" }
      end
    end
  end

  module Cases
    DATA_HANDLING_EXAMPLES = [
      *(0..3).map { "deep-dive/data-handling/examples##{_1}" }.map do |example|
        Case.new(example:, translation: Examples::DataHandlingExamples, outcomes: ["shown"])
      end,
      Case.new(
        example: "deep-dive/data-handling/examples#4",
        translation: Examples::DataHandlingExamples,
        outcomes: %w[shown article_summary]
      ),
      Case.new(
        example: "deep-dive/data-handling/examples#5",
        translation: Examples::DataHandlingExamples,
        outcomes: ["shown"]
      )
    ].freeze
  end
end
