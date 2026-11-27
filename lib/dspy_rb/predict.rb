# frozen_string_literal: true

module DSPyRb
  # DSPy's Predict, which Python builds afresh for each call: DSPyRb::Predict[signature, instructions: "..."].
  class Predict < Dry::Struct
    schema schema.strict

    attribute(:signature, Wire::Types::Strict::Class.constructor { |signature| Signature.for(signature) })
    attribute? :instructions, Wire::Types::Strict::String

    # The key it is made with; the text reads as given_instruction, and the one DSPy holds as instruction.
    private :instructions

    def self.[](signature, **) = new(signature:, **)

    def call(**inputs)
      context = Execution::Context.current

      context.collector&.stop_if_stopped
      exchange = Execution::Context.ask(Wire::CallRequest, **request(inputs, context))

      outcome(exchange, context.collector)
    end

    def with_instructions(text) = new(instructions: text)

    # The text given here, else in the signature; nil leaves DSPy's default.
    def given_instruction = instructions || signature.instructions

    # The text DSPy holds: the one given, else DSPy's default, read back.
    def instruction
      return given_instruction if given_instruction

      reply = Execution::Context.ask(Wire::Describe, predictor: description).reply

      raise Error.of(reply) unless reply.is_a?(Wire::Described)

      reply.instruction
    end

    def component_name(name) = name

    private

    def description
      Wire::Predictor.new({ kind: "predict", fields: signature.fields, instructions: given_instruction }.compact)
    end

    def request(inputs, context)
      lm = context.lm || DSPyRb.config.lm

      raise Error, "no LM: set DSPyRb.config.lm, or pass one to DSPyRb.context" unless lm

      {
        predictor: description,
        component: context.collector&.name(self),
        lm:,
        adapter: context.adapter || DSPyRb.config.adapter,
        inputs:
      }.compact
    end

    # Each model call reached the context's listeners as it completed; a failed or stopped call's spend counts too.
    def outcome(exchange, collector)
      spend = exchange.spend

      collector&.add(spend) if spend

      return Prediction.new(values: exchange.reply.outputs, spend:) if exchange.reply.is_a?(Wire::Completed)

      error = exchange.error

      return collector.stop(error) if collector && error.is_a?(Stopped)

      raise error
    end
  end
end
