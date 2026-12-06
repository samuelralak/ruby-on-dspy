# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's ToolCalls, as a ReAct's history holds a turn's calls and their results (predict/react.py:286-293).
    class ToolCalls < ::Hash
      # YAML writes it plain, as JSON carries it, so YAML.safe_load reads it back.
      def encode_with(coder)
        coder.represent_object(nil, Types.carried(to_h))
      end
    end
  end
end
