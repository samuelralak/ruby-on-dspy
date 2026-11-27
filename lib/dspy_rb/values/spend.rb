# frozen_string_literal: true

module DSPyRb
  module Values
    # What model calls were spent: those that arrived, those Python could not record, and those running at the reply.
    class Spend < Dry::Struct
      schema schema.strict

      attribute :calls, Wire::Types::Strict::Array.of(Wire::Call).default([].freeze)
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
