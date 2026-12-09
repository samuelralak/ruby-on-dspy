# frozen_string_literal: true

module DSPyRb
  module Values
    # The base of media, decisions and records, DSPy's pydantic models: made from their fields by name, carried as them.
    class Model < Wire::Structure
      transform_keys(&:to_sym)

      # YAML writes it plain, as JSON carries it, so YAML.safe_load reads it back.
      def encode_with(coder)
        coder.represent_map(nil, Types.carried(self))
      end
    end
  end
end
