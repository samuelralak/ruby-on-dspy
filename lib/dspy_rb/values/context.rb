# frozen_string_literal: true

module DSPyRb
  module Values
    # What the requests made in one place go by: LM, adapter, hooks, collecting program and callback served.
    class Context < Dry::Struct
      schema schema.strict

      # A DSPyRb::LM or DummyLM, which the requests go by its description.
      attribute :lm, Wire::Types.Interface(:description).optional
      attribute :adapter, Wire::Adapter.optional
      attribute :on_call, Wire::Types::Strict::Array.of(Wire::Types.Interface(:call))
      attribute :before_call, Wire::Types::Strict::Array.of(Wire::Types.Interface(:call))

      # Each takes a block, and runs it around the code the gem runs for the caller on a thread of its own.
      attribute :around, Wire::Types::Strict::Array.of(Wire::Types.Interface(:call))
      attribute :collector, Wire::Types.Interface(:add, :name).optional
      attribute :callback, Wire::Types.Interface(:ask).optional

      # Set while gates run, so a model call made in one is refused.
      attribute :gating, Wire::Types::Strict::Bool

      NONE = new(
        lm: nil,
        adapter: nil,
        on_call: [],
        before_call: [],
        around: [],
        collector: nil,
        callback: nil,
        gating: false
      )
    end
  end
end
