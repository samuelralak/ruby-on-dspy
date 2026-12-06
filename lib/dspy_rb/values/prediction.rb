# frozen_string_literal: true

module DSPyRb
  module Values
    # A predictor's or a program's outputs as readers, with what its model calls spent.
    class Prediction < Dry::Struct
      schema schema.strict

      attribute(:values, Wire::Types::Strict::Hash.constructor { |values| outputs(values) })
      attribute :spend, Spend

      # DSPy's Prediction(**values), as Prediction[answer: "Paris"].
      def self.[](**values)
        of(values)
      end

      # Outputs by name, with what was spent for them.
      def self.of(values, spend = Spend.new)
        new(values:, spend:)
      end

      # Its outputs by name, none hidden by its readers, what it owns frozen and any other object kept as given.
      def self.outputs(values)
        Types.frozen(Types.shown(Wire::Json.keyed(values), Prediction, "an output"))
      end

      private_class_method :outputs

      def with_spend(spend)
        raise Error, "a Prediction's spend is a DSPyRb::Spend, not #{Error.class_of(spend)}" unless spend.is_a?(Spend)

        new(spend:)
      end

      # DSPy's pred["answer"].
      def [](name)
        values.fetch(name.to_sym)
      end

      def to_h
        values
      end

      # Dry::Struct's own to_hash reads the struct's attributes through [].
      alias to_hash to_h

      # YAML writes its outputs plain, as JSON carries them, so YAML.safe_load reads them back.
      def encode_with(coder)
        coder.represent_map(nil, Types.carried(self))
      end

      def respond_to_missing?(name, include_private = false)
        values.key?(name) || super
      end

      def method_missing(name, *arguments)
        return values[name] if arguments.empty? && values.key?(name)

        super
      end
    end
  end
end
