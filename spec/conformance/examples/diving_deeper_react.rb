# frozen_string_literal: true

# Copied and translated from DSPy's docs under DSPy's MIT licence, whose notice is spec/conformance/LICENSE-DSPy.

module Conformance
  module Examples
    # diving-deeper/react: a ReAct over lookup, then the same agent with native, parallel tool calls.
    class DivingDeeperReAct
      include Translation

      attr_reader :agent, :result

      # #0's lookup, on the search index the page leaves undefined.
      class Lookup < DSPyRb::Tool
        desc "Look up information relevant to a query."
        arg :query, String

        def call(query:)
          search_index(query)
        end

        private

        def search_index(query)
          "Notes on #{query}."
        end
      end

      def block0
        @agent = DSPyRb::ReAct["question -> answer", tools: [Lookup.new], max_iters: 10]
        @result = agent.call(question: "What is DSPy?")
      end

      def block2
        adapter = DSPyRb::Adapter.chat(use_native_function_calling: true, parallel_tool_calls: true)

        @result = DSPyRb.context(adapter:) { agent.call(question: "Compare two releases.") }
      end
    end
  end

  module Cases
    REACT_GIVEN = Given.new(
      python: <<~PYTHON,
        def search_index(query):
            return f"Notes on {query}."
      PYTHON
      because: "the page's lookup reads a search index it leaves undefined"
    )

    # #0's question, a lookup then submit; #2's, two lookups at once then submit; newest first.
    REACT_TURNS = [
      turn("Done.", ["submit", { answer: "3.3 streams." }], match: "Notes on DSPy 3.3."),
      turn("Both.", *["DSPy 3.2", "DSPy 3.3"].map { ["lookup", { query: _1 }] }, match: "Compare two releases."),
      turn("Done.", ["submit", { answer: "A framework." }], match: "Notes on DSPy."),
      turn("Look it up.", ["lookup", { query: "DSPy" }])
    ].freeze

    DIVING_DEEPER_REACT = %w[diving-deeper/react#0 diving-deeper/react#2].map do |example|
      Case.new(
        example:,
        translation: Examples::DivingDeeperReAct,
        outcomes: ["result"],
        given: REACT_GIVEN,
        script: REACT_TURNS,
        live: true
      )
    end.freeze
  end
end
