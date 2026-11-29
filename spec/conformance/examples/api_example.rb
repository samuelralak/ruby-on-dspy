# frozen_string_literal: true

# Copied and translated from DSPy's docs under DSPy's MIT licence, whose notice is spec/conformance/LICENSE-DSPy.

module Conformance
  module Examples
    # api/primitives/Example: the doctests in DSPy's Example docstrings (dspy/primitives/example.py).
    class ApiExample
      include Translation

      # Example.copy.
      def doc0
        ex = DSPyRb::Example[question: "Why?", answer: "Because."]

        show ex.copy(answer: "No reason.")
      end

      # Example.get: DSPy's get is Ruby's [], and with a default fetch.
      def doc1
        ex = DSPyRb::Example[name: "Alice"]

        show ex[:name], ex.fetch(:city, "Unknown")
      end

      # Example.inputs.
      def doc2
        ex = DSPyRb::Example[question: "Why?", answer: "Because."].with_inputs(:question)

        show ex.inputs
      end

      # Example.items.
      def doc3
        show DSPyRb::Example[question: "Why?", answer: "Because."].items
      end

      # Example.keys.
      def doc4
        show DSPyRb::Example[question: "Why?", answer: "Because."].keys
      end

      # Example.labels.
      def doc5
        ex = DSPyRb::Example[question: "Why?", answer: "Because."].with_inputs(:question)

        show ex.labels
      end

      # Example.toDict, which is to_h.
      def doc6
        show DSPyRb::Example[question: "Why?", answer: "Because."].to_h
      end

      # Example.values.
      def doc7
        show DSPyRb::Example[question: "Why?", answer: "Because."].values
      end

      # The inputs' keys and the labels'.
      def doc8
        ex = DSPyRb::Example[question: "Why?", answer: "Because."].with_inputs(:question)

        show ex.inputs.keys, ex.labels.keys
      end

      # Example.without.
      def doc9
        ex = DSPyRb::Example[question: "Why?", answer: "Because.", source: "web"]

        show ex.without(:source)
      end

      # The class's docstring, from here on.
      def doc10
        example = DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"].with_inputs(:question)

        show example.question, example.answer, example.inputs.to_h
      end

      # DSPy's example["question"] is Ruby's fetch, which raises for a field it lacks.
      def doc11
        record = { question: "What is 2+2?", answer: "4" }
        example = DSPyRb::Example[**record].with_inputs(:question)

        show example.fetch(:question), example.labels.answer
      end

      def doc12
        example = DSPyRb::Example[question: "What is the weather?", answer: "It's sunny"].with_inputs(:question)

        show example.inputs.question, example.labels.answer
      end

      def doc13
        trainset = [
          DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question),
          DSPyRb::Example[question: "What is 3+3?", answer: "6"].with_inputs(:question)
        ]

        show trainset[0].inputs.to_h
      end

      def doc14
        gold = DSPyRb::Example[question: "What is 1+1?", answer: "2"].with_inputs(:question)
        pred = DSPyRb::Prediction[answer: "2"]

        show exact_match_metric?(gold, pred)
      end

      # DSPy's "name" in example is key?.
      def doc15
        example = DSPyRb::Example[name: "Alice", age: 30].with_inputs(:name)

        show example.key?(:name), example.fetch(:city, "Unknown")
      end

      private

      def exact_match_metric?(example, pred, _trace = nil)
        example.answer.downcase == pred.answer.downcase
      end
    end
  end

  module Cases
    API_EXAMPLE = Array.new(16) do |each|
      Case.new(example: "api/primitives/Example#doc#{each}", translation: Examples::ApiExample, outcomes: ["shown"])
    end.freeze
  end
end
