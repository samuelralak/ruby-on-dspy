# frozen_string_literal: true

module DSPyRb
  module Values
    # A predictor's or a program's outputs as readers, with what its model calls spent.
    class Prediction < Dry::Struct
      schema schema.strict
      include Public

      # Its hash worked out on each call, since Dry::Struct keeps one that Marshal and YAML carry to another process.
      include Dry::Equalizer(:__attributes__, inspect: false)

      attribute(:values, Wire::Types::Strict::Hash.constructor { |values| outputs(values) })
      attribute :spend, Spend

      # A predictor call's candidates, each a Prediction, as DSPy's Completions gives them; nil for one made here.
      attribute?(:completions, Wire::Types::Strict::Array.constructor { |candidates| Types.frozen(candidates) })

      # DSPy's Prediction(**values), as Prediction[answer: "Paris"].
      def self.[](**values)
        of(values)
      end

      # Outputs by name, with what was spent for them.
      def self.of(values, spend = Spend.new)
        new(values:, spend:)
      end

      # A call's outputs as Python gave them, with its candidates: those asked for, else its own, shared, as the one.
      def self.completed(reply, spend)
        values = Types.frozen(Types.retyped(reply.outputs, reply.typed))
        several = reply.completions&.map { of(Types.retyped(_1.record, _1.typed)) }

        new(values:, spend:, completions: several || [of(values)])
      end

      # Its outputs by name, none hidden by its readers, a Noul's with ? too, what it owns frozen and others as given.
      def self.outputs(values)
        keyed = Wire::Json.keyed(values)
        asked = keyed.filter_map { |name, value| name if value.is_a?(Noul) }

        Types.frozen(Types.shown(keyed, Prediction, "an output", asked:))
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
        values.transform_values { _1.is_a?(Noul) ? _1.value : _1 }.freeze
      end

      # Dry::Struct's own to_hash reads the struct's attributes through [].
      alias to_hash to_h

      # Its outputs as to_h gives them, and its values and spend where a pattern names them; **rest names none.
      def deconstruct_keys(keys)
        named = keys ? { values:, spend: }.slice(*keys) : {}

        { **to_h, **named }
      end

      # YAML writes its outputs plain, as JSON carries them, so YAML.safe_load reads them back.
      def encode_with(coder)
        coder.represent_map(nil, Types.carried(self))
      end

      def respond_to_missing?(name, include_private = false)
        values.key?(name) || !yes_or_no(name).nil? || super
      end

      # An output by its name, and a yes-or-no one's answer by its name with ?, as ActiveRecord's attribute? reads one.
      def method_missing(name, *arguments)
        return super unless arguments.empty?

        answered = yes_or_no(name)

        return answered unless answered.nil?
        return super unless values.key?(name)

        if values[name].is_a?(Noul)
          # Read bare, a decision would be a yes in Ruby's eyes whatever it said, so it is refused, naming both readers.
          raise BareDecision,
                "#{name} is a yes-or-no decision, and Ruby reads every object but nil and false as yes: ask " \
                "result.#{name}? for true or false, or read result[:#{name}] for its value, probability and confidence"
        end

        values[name]
      end

      private

      # A yes-or-no output's answer, true or false, asked by its name with ?; nil for any other name.
      def yes_or_no(name)
        held = values[name.to_s.delete_suffix("?").to_sym] if name.end_with?("?")
        held = held.value if held.is_a?(Noul)

        held if [true, false].include?(held)
      end
    end
  end
end
