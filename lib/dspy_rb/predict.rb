# frozen_string_literal: true

module DSPyRb
  # DSPy's Predict, which Python builds afresh for each call: DSPyRb::Predict[signature, instructions: "..."].
  class Predict
    extend Dry::Initializer

    # What Python builds it from: its kind, its signature's fields, and the text given here, else in the signature.
    param :predictor, Wire::Types.Instance(Wire::Predictor), reader: :private

    def self.[](signature, instructions: nil) = built(signature, kind: "predict", instructions:)

    # Python's description of a predictor of `kind` for `signature`.
    def self.built(signature, instructions:, **fields)
      signature = Signature.for(signature)
      instructions ||= signature.instructions

      new(Wire::Predictor.new({ fields: signature.fields, instructions:, **fields }.compact))
    end

    private_class_method :new, :built

    def call(**inputs) = Execution::Step.new(self, predictor).call(inputs)

    def with_instructions(text) = self.class.send(:new, predictor.new(instructions: text))

    # The text given here or in its signature; nil leaves DSPy's default.
    def given_instruction = predictor.instructions

    # The text DSPy holds: the one given, else DSPy's default, read back.
    def instruction = given_instruction || Execution::Step.new(self, predictor).described

    def component_name(name) = name
  end
end
