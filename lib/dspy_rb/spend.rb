# frozen_string_literal: true

module DSPyRb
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
      Spend.new(calls: calls + other.calls, unrecorded: unrecorded + other.unrecorded, running: running + other.running)
    end
  end
end
