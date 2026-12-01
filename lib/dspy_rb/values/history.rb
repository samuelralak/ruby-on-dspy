# frozen_string_literal: true

module DSPyRb
  module Values
    # A ReAct's history as a Hash, which goes back to DSPy as its History (predict/react.py:176).
    class History < ::Hash
      # YAML writes it plain, as JSON does, so YAML.safe_load reads it back.
      def encode_with(coder)
        coder.represent_object(nil, to_h)
      end
    end
  end
end
