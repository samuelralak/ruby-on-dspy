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
      fields = request(inputs, context)
      reply = Runtime::Registry.current.ask(Wire::CallRequest, **fields)

      report(reply, context)
      outcome(reply, context.collector)
    end

    def with_instructions(text) = new(instructions: text)

    # The text given here, else in the signature; nil leaves DSPy's default.
    def given_instruction = instructions || signature.instructions

    # The text DSPy holds: the one given, else DSPy's default, read back.
    def instruction
      return given_instruction if given_instruction

      reply = Runtime::Registry.current.ask(Wire::Describe, predictor: description)

      raise Wire.error_for(reply) unless reply.is_a?(Wire::Described)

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

    # A failed or stopped call's model calls are reported too.
    def report(reply, context)
      return unless reply.respond_to?(:calls)

      reply.calls.each do |call|
        context.on_call.each { _1.call(call) }

        context.collector&.add(call)
      end

      context.collector&.add_unrecorded(reply.unrecorded)
    end

    def outcome(reply, collector)
      if reply.is_a?(Wire::Completed)
        return Prediction.new(values: reply.outputs, calls: reply.calls, unrecorded: reply.unrecorded)
      end

      return collector.stop(reply) if collector && reply.is_a?(Wire::Stopped)

      raise Wire.error_for(reply)
    end
  end
end
