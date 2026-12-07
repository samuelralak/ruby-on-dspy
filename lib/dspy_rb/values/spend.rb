# frozen_string_literal: true

module DSPyRb
  module Values
    # What model calls were spent: those that arrived, those Python could not record, and those running at the reply.
    class Spend < Dry::Struct
      schema schema.strict
      include Public

      # Its hash worked out on each call, since Dry::Struct keeps one that Marshal and YAML carry to another process.
      include Dry::Equalizer(:__attributes__, inspect: false)

      # Its type checks its default with it, so it comes first.
      def self.frozen(calls)
        Ractor.make_shareable(calls.map(&Wire::Call))
      end

      # Frozen, so a prediction's or an error's spend stays as it was.
      attribute :calls, Wire::Types::Strict::Array.constructor { |calls| Spend.frozen(calls) }.default([].freeze)
      attribute :unrecorded, Wire::UNRECORDED
      attribute :running, Wire::RUNNING

      # Two spends as one, as a program's sums its predictors'.
      def +(other)
        unrecorded = self.unrecorded + other.unrecorded

        Spend.new(calls: calls + other.calls, unrecorded:, running: running + other.running)
      end
    end
  end
end
