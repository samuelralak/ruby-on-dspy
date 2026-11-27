# frozen_string_literal: true

module DSPyRb
  # A predictor's or a program's outputs as readers, with its model calls.
  class Prediction < Dry::Struct
    schema schema.strict

    attribute(:values, Wire::Types::Strict::Hash.constructor { |values| values.transform_keys(&:to_sym) })
    attribute :calls, Wire::Types::Strict::Array.of(Wire::Call)

    # DSPy's Prediction(**values), as Prediction[answer: "Paris"].
    def self.[](**values) = new(values:, calls: [])

    def with_calls(calls) = new(calls:)

    def to_h = values

    def respond_to_missing?(name, include_private = false) = values.key?(name) || super

    def method_missing(name, *arguments)
      return values[name] if arguments.empty? && values.key?(name)

      super
    end
  end
end
