# frozen_string_literal: true

module DSPyRb
  module Values
    # What the requests made in one place go by: LM, adapter, listeners, collecting program and callback served.
    class Context < Dry::Struct
      schema schema.strict

      attribute :lm, (Wire::LM | Wire::HostLM).optional
      attribute :adapter, Wire::Adapter.optional
      attribute :on_call, Wire::Types::Strict::Array.of(Wire::Types.Interface(:call))
      attribute :collector, Wire::Types.Interface(:add, :name).optional
      attribute :callback, Wire::Types.Interface(:ask).optional

      NONE = new(lm: nil, adapter: nil, on_call: [], collector: nil, callback: nil)
    end
  end
end
