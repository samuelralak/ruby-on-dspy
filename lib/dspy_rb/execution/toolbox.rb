# frozen_string_literal: true

module DSPyRb
  module Execution
    # A ReAct's Ruby tools, each called back as DSPy asks: with the arguments it parsed, and the defaults it left out.
    class Toolbox
      extend Dry::Initializer

      param :tools, Wire::Types::Strict::Array, reader: :private

      # What the tool DSPy names returns.
      def call(message)
        raise Error, "a ReAct takes no #{message.kind} callback" unless message.is_a?(Wire::ToolCall)

        tool = named.fetch(message.tool) { raise Error, "no tool is named #{message.tool}" }

        tool.call(**tool.class.defaults, **Values::Types.retyped(message.args, message.typed))
      end

      private

      # The last of a name wins, as in DSPy's own table of them (dspy/predict/react.py:74).
      def named
        tools.to_h { [_1.class.tool_name, _1] }
      end
    end
  end
end
