# frozen_string_literal: true

# Copied and translated from DSPy's docs under DSPy's MIT licence, whose notice is spec/conformance/LICENSE-DSPy.

module Conformance
  module Examples
    # api/primitives/Tool: its docstring's example (dspy/adapters/types/tool.py:136).
    class ApiTool
      include Translation

      attr_reader :tool

      # foo, a Ruby tool: its arguments declared, its default in arg alone.
      class Foo < DSPyRb::Tool
        arg :x, Integer
        arg :y, String, default: "hello"

        def call(x:, y:)
          x.to_s + y
        end
      end

      def doc0
        @tool = Foo.new

        show tool.args
      end
    end
  end

  module Cases
    API_TOOL = [
      Case.new(
        example: "api/primitives/Tool#doc0",
        translation: Examples::ApiTool,
        outcomes: %w[shown tool],
        given: Given.new(
          python: "from dspy import Tool",
          because: "the API page names the class it documents, which its example builds unimported"
        )
      )
    ].freeze
  end
end
