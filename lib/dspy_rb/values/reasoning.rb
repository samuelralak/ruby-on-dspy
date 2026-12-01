# frozen_string_literal: true

module DSPyRb
  module Values
    # A ChainOfThought's reasoning as text, which goes back to DSPy as its Reasoning (predict/chain_of_thought.py:46).
    class Reasoning < ::String
      # YAML writes it plain, as JSON does, so YAML.safe_load reads it back.
      def encode_with(coder)
        coder.represent_object(nil, to_s)
      end
    end
  end
end
