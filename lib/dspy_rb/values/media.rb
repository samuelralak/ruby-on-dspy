# frozen_string_literal: true

module DSPyRb
  module Values
    # One of DSPy's media types, frozen pydantic models (adapters/types/image.py:28-33); pp shows its inspect.
    class Media < Dry::Struct
      schema schema.strict

      # Its hash worked out on each call, since Dry::Struct keeps one that Marshal and YAML carry to another process.
      include Dry::Equalizer(:__attributes__, inspect: false)

      transform_keys(&:to_sym)

      # A field's text, frozen as the value's own.
      Text = Wire::Types::Strict::String.constructor { |text| Types.frozen(text) }

      # YAML writes it plain, as JSON carries it, so YAML.safe_load reads it back.
      def encode_with(coder)
        coder.represent_map(nil, Types.carried(self))
      end
    end
  end
end
