# frozen_string_literal: true

module DSPyRb
  module Values
    # What model calls were spent: the calls as they arrived, those Python could not record, those still running as it
    # replied, and the one request they were made for, when they were.
    class Spend < Dry::Struct
      schema schema.strict

      attribute :calls, Wire::Types::Strict::Array.of(Wire::Call).default([].freeze)
      attribute :unrecorded, Wire::UNRECORDED
      attribute :running, Wire::RUNNING
      attribute? :request, Wire::Types::Id

      # Two spends as one, as a program's sums its predictors'.
      def +(other)
        unrecorded = self.unrecorded + other.unrecorded

        Spend.new(calls: calls + other.calls, unrecorded:, running: running + other.running)
      end
    end
  end
end
