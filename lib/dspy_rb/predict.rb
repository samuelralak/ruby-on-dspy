# frozen_string_literal: true

module DSPyRb
  # DSPy's Predict, which Python builds afresh for each call: DSPyRb::Predict[signature, instructions: "..."].
  class Predict
    extend Dry::Initializer

    # What Python builds it from: its kind, its fields, its demos, and the text given here, else in the signature.
    param :predictor, Wire::Types.Instance(Wire::Predictor)

    def self.[](signature, instructions: nil, demos: nil)
      built(signature, kind: "predict", instructions:, demos:)
    end

    # Python's description of a predictor of its form (`kind`, and a ChainOfThought's `reasoning`) for `signature`.
    def self.built(signature, instructions:, demos:, **form)
      signature = Signature.for(signature)
      instructions ||= signature.instructions
      demos &&= Values::Types::Examples[demos].map(&:wire)

      new(Wire::Predictor.new({ fields: signature.fields, instructions:, demos:, **form }.compact))
    end

    private_class_method :built

    def call(**inputs)
      Execution::Step.new(self).call(predictor, inputs)
    end

    def with_instructions(text)
      rebuilt(predictor.new(instructions: text))
    end

    def with_demos(examples)
      rebuilt(predictor.new(demos: Values::Types::Examples[examples].map(&:wire)))
    end

    # The Examples DSPy shows the model before the inputs.
    def demos
      (predictor.demos || []).map { Values::Example.of(_1) }
    end

    # The text given here or in its signature; nil leaves DSPy's default.
    def given_instruction
      predictor.instructions
    end

    # The text DSPy holds: the one given, else DSPy's default, read back.
    def instruction
      given_instruction || Execution::Step.new(self).described(predictor)
    end

    def component_name(name)
      name
    end

    private

    # A copy of it, built from `predictor`.
    def rebuilt(predictor)
      self.class.new(predictor)
    end
  end
end
