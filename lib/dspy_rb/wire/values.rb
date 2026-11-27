# frozen_string_literal: true

module DSPyRb
  module Wire
    # DSPyRb::Example as it crosses: every field in order, dspy_ ones too, and its input keys once they are set.
    class Example < Shape
      attribute :record, Types::Values
      attribute? :input_keys, Types::Strict::Array.of(Types::Name)
    end
  end
end
