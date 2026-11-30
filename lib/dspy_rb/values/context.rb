# frozen_string_literal: true

module DSPyRb
  module Values
    # What the requests made in one place go by: LM, adapter, listeners, collecting program and callback served.
    class Context < Dry::Struct
      schema schema.strict

      # A DSPyRb::LM or DummyLM, which the requests go by its description.
      attribute :lm, Wire::Types.Interface(:description).optional
      attribute :adapter, Wire::Adapter.optional
      attribute :on_call, Wire::Types::Strict::Array.of(Wire::Types.Interface(:call))
      attribute :collector, Wire::Types.Interface(:add, :name).optional
      attribute :callback, Wire::Types.Interface(:ask).optional

      NONE = new(lm: nil, adapter: nil, on_call: [], collector: nil, callback: nil)
    end
  end
end
