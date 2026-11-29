# frozen_string_literal: true

module DSPyRb
  # DSPy's Predict, which Python builds afresh for each call: DSPyRb::Predict[signature, instructions: "..."].
  class Predict
    extend Dry::Initializer

    # What Python builds it from: its kind, its fields, its demos, and the text given here, else in the signature; a
    # refusal names the kind being made.
    param :predictor, proc { |given, program| described(given, program.class) }

    def self.[](signature, instructions: nil, demos: nil)
      built(signature, kind: "predict", instructions:, demos:)
    end

    # Python's description of a predictor of its form (`kind`, and a ChainOfThought's `reasoning`) for `signature`.
    def self.built(signature, instructions:, demos:, **form)
      signature = Signature.for(signature, name)
      instructions ||= signature.instructions
      demos &&= Values::Types::Examples[demos].map(&:wire)

      described = { fields: signature.fields, instructions:, demos:, **form }

      new(Wire::Departure.taken(Wire::Predictor, described.compact, name))
    end

    # Its builder's call, by the arguments it needs, as a refusal of `new` advises it: DSPyRb::ReAct[signature, tools:].
    def self.builder
      needed = method(:[]).parameters.filter_map { |kind, argument| { req: argument, keyreq: "#{argument}:" }[kind] }

      "#{name}[#{needed.join(", ")}]"
    end

    # The description `new` takes for `kind`; a signature, among all else, is its builder's.
    def self.described(given, kind)
      return given if given.is_a?(Wire::Predictor)

      raise Error, "#{kind.name}.new takes the description Python builds it from: make one with #{kind.builder}"
    end

    private_class_method :built, :described

    def call(**inputs)
      Execution::Step.new(self).call(predictor, inputs)
    end

    def with_instructions(text)
      changed = { **predictor.attributes, instructions: text }

      rebuilt(Wire::Departure.taken(Wire::Predictor, changed, "#{self.class}#with_instructions"))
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
