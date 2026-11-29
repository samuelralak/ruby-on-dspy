# frozen_string_literal: true

# Copied and translated from DSPy's docs under DSPy's MIT licence, whose notice is spec/conformance/LICENSE-DSPy.

module Conformance
  module Examples
    # cheatsheet: a ReAct with no tools of its own, an Evaluate, and a tool called by itself.
    class Cheatsheet
      include Translation

      attr_reader :react_module, :result, :evaluate_program, :tool

      # #9's names, which the page leaves undefined.
      NUM_THREADS = 2
      NUM_ROWS_TO_DISPLAY = 2

      # #1.
      class BasicQA < DSPyRb::Signature
        instructions "Answer questions with short factoid answers."

        input :question
        output :answer, desc: "often between 1 and 5 words"
      end

      # #25's search_web.
      class SearchWeb < DSPyRb::Tool
        desc "Search the web for information"
        arg :query, String

        def call(query:)
          "Search results for: #{query}"
        end
      end

      def block1
        BasicQA
      end

      def block4
        @react_module = DSPyRb::ReAct[BasicQA, tools: []]
        question = "Sarah has 5 apples. She buys 7 more apples from the store. How many apples does Sarah have now?"

        @result = react_module.call(question:)

        show "Question: #{question}"
        show "Final Predicted Answer (after ReAct process): #{result.answer}"
      end

      def block9
        options = { num_threads: NUM_THREADS, display_progress: true, display_table: NUM_ROWS_TO_DISPLAY }

        @evaluate_program = DSPyRb::Evaluate[devset:, metric: method(:your_defined_metric?), **options]

        show evaluate_program.call(your_dspy_program)
      end

      # Called directly, as DSPy's Tool calls its function.
      def block25
        @tool = SearchWeb.new
        @result = tool.call(query: "Python programming")
      end

      private

      def devset
        [
          DSPyRb::Example[question: "Capital of France?", answer: "Paris"].with_inputs(:question),
          DSPyRb::Example[question: "Capital of Italy?", answer: "Rome"].with_inputs(:question)
        ]
      end

      def your_defined_metric?(example, pred, _trace = nil)
        example.answer == pred.answer
      end

      def your_dspy_program
        DSPyRb::ChainOfThought["question -> answer"]
      end
    end
  end

  module Cases
    CHEATSHEET = [
      Case.new(
        example: "cheatsheet#4",
        translation: Examples::Cheatsheet,
        outcomes: ["shown"],
        script: [turn("5 + 7 = 12.", ["submit", { answer: "12" }])],
        live: true
      ),
      Case.new(
        example: "cheatsheet#9",
        translation: Examples::Cheatsheet,
        outcomes: ["shown"],
        given: Given.new(
          python: <<~PYTHON,
            devset = [
                dspy.Example(question="Capital of France?", answer="Paris").with_inputs("question"),
                dspy.Example(question="Capital of Italy?", answer="Rome").with_inputs("question"),
            ]


            def your_defined_metric(example, pred, trace=None):
                return example.answer == pred.answer


            NUM_THREADS = 2
            num_rows_to_display = 2
            your_dspy_program = dspy.ChainOfThought("question -> answer")
          PYTHON
          because: "the page's evaluate is a fragment: its devset, metric, threads, rows and program are the reader's"
        ),
        script: [{ fields: { reasoning: "It is the capital.", answer: "Paris" } }],
        concurrent: true,
        live: true
      ),
      Case.new(example: "cheatsheet#25", translation: Examples::Cheatsheet, outcomes: %w[tool result])
    ].freeze
  end
end
