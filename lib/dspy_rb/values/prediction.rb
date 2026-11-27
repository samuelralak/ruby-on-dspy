# frozen_string_literal: true

module DSPyRb
  module Values
    # A predictor's or a program's outputs as readers, with what its model calls spent.
    class Prediction < Dry::Struct
      schema schema.strict

      # Copied and frozen through, so nothing a reader gives can change them.
      attribute(:values, Wire::Types::Strict::Hash.constructor { |values| Prediction.frozen(values) })
      attribute :spend, Spend

      # DSPy's Prediction(**values), as Prediction[answer: "Paris"].
      def self.[](**values) = of(values)

      # Outputs by name, with what was spent for them.
      def self.of(values, spend = Spend.new) = new(values: outputs(values), spend:)

      def self.frozen(values) = Ractor.make_shareable(values.transform_keys(&:to_sym), copy: true)

      # Outputs by name, each refused, by its name alone, when one of these readers would answer for it instead.
      def self.outputs(values)
        values.each_key do |name|
          next unless public_method_defined?(name)

          raise ArgumentError,
                "an output named #{name} would be hidden by DSPyRb::Prediction##{name}: name it otherwise"
        end
      end

      def with_spend(spend) = new(spend:)

      # DSPy's pred["answer"].
      def [](name) = values.fetch(name.to_sym)

      def to_h = values

      # Dry::Struct's own to_hash reads the struct's attributes through [].
      alias to_hash to_h

      def respond_to_missing?(name, include_private = false) = values.key?(name) || super

      def method_missing(name, *arguments)
        return values[name] if arguments.empty? && values.key?(name)

        super
      end
    end
  end
end
