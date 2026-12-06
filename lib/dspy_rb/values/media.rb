# frozen_string_literal: true

module DSPyRb
  module Values
    # One of DSPy's media types, frozen pydantic models (adapters/types/image.py:28-33); pp shows its inspect.
    class Media < Dry::Struct
      schema schema.strict
      transform_keys(&:to_sym)

      # A field's text, frozen as the value's own.
      Text = Wire::Types::Strict::String.constructor { |text| Types.frozen(text) }
    end
  end
end
