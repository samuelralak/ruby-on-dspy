# frozen_string_literal: true

# Copied and translated from DSPy's docs under DSPy's MIT licence, whose notice is spec/conformance/LICENSE-DSPy.

module Conformance
  module Examples
    # diving-deeper/tools: a function as a tool, renamed, and called natively.
    class DivingDeeperTools
      include Translation

      attr_reader :agent, :search_tool, :result

      # The index the page leaves undefined: five passages for any query.
      class Index
        def search(query, limit: 5)
          Array.new(limit) { "#{query}: passage #{_1}" }
        end
      end

      # #0's search, on the index it is given.
      class Search < DSPyRb::Tool
        extend Dry::Initializer

        desc "Search the knowledge base for relevant passages."
        arg :query, String
        arg :limit, Integer, default: 5

        option :index, reader: :private

        def call(query:, limit:)
          index.search(query, limit:)
        end
      end

      # #2's name and description for the same search.
      class SearchDocs < Search
        tool_name "search_docs"
        desc "Search the product documentation."
      end

      def block0
        @search = Search.new(index: Index.new)
      end

      def block1
        @agent = DSPyRb::ReAct["question -> answer", tools: [@search]]
      end

      def block2
        @search_tool = SearchDocs.new(index: Index.new)
      end

      def block4
        adapter = DSPyRb::Adapter.chat(use_native_function_calling: true)

        @result = DSPyRb.context(adapter:) { agent.call(question: "What changed in DSPy 3.3?") }
      end
    end
  end

  module Cases
    TOOLS_GIVEN = Given.new(
      python: <<~PYTHON,
        import types

        index = types.SimpleNamespace(search=lambda query, limit=5: [f"{query}: passage {n}" for n in range(limit)])
      PYTHON
      because: "the page's search reads an index it leaves undefined"
    )

    DIVING_DEEPER_TOOLS = [
      Case.new(
        example: "diving-deeper/tools#1",
        translation: Examples::DivingDeeperTools,
        outcomes: ["agent"],
        given: TOOLS_GIVEN
      ),
      Case.new(
        example: "diving-deeper/tools#2",
        translation: Examples::DivingDeeperTools,
        outcomes: ["search_tool"],
        given: TOOLS_GIVEN
      ),
      Case.new(
        example: "diving-deeper/tools#4",
        translation: Examples::DivingDeeperTools,
        outcomes: ["result"],
        given: TOOLS_GIVEN,
        script: [
          turn("Done.", ["submit", { answer: "Streaming." }], match: "passage 0"),
          turn("Search.", ["search", { query: "DSPy 3.3" }])
        ],
        live: true
      )
    ].freeze
  end
end
