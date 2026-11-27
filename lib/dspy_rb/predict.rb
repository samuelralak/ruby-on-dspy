# frozen_string_literal: true

module DSPyRb
  # DSPy's Predict, which Python builds afresh for each call: DSPyRb::Predict[signature, instructions: "..."].
  class Predict < Dry::Struct
    schema schema.strict

    attribute(:signature, Wire::Types::Strict::Class.constructor { |signature| Signature.for(signature) })
    attribute? :instructions, Wire::Types::Strict::String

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

    def instruction
      return raw_instructions if raw_instructions

      reply = Runtime::Registry.current.ask(Wire::Describe, predictor: description)

      raise Wire.error_for(reply) unless reply.is_a?(Wire::Described)

      reply.instruction
    end

    def component_name(name) = name

    private

    # The text given, else the signature's own; none leaves DSPy's default.
    def raw_instructions = instructions || signature.instructions

    def description
      Wire::Predictor.new({ kind: "predict", fields: signature.fields, instructions: raw_instructions }.compact)
    end

    def request(inputs, context)
      lm = context.lm || DSPyRb.config.lm

      raise Error, "no LM: set DSPyRb.config.lm, or pass one to DSPyRb.context" unless lm

      {
        predictor: description,
        component: context.collector&.name(self),
        lm: lm.is_a?(LM) ? lm.description : lm,
        adapter: context.adapter || DSPyRb.config.adapter,
        inputs:
      }.compact
    end

    # A failed call's model calls are reported too.
    def report(reply, context)
      calls = reply.respond_to?(:calls) ? reply.calls : []

      calls.each do |call|
        context.on_call.each { _1.call(call) }

        context.collector&.add(call)
      end
    end

    def outcome(reply, collector)
      return Prediction.new(values: reply.outputs, calls: reply.calls) if reply.is_a?(Wire::Completed)
      return collector.stop(reply) if collector && reply.is_a?(Wire::Stopped)

      raise Wire.error_for(reply)
    end
  end
end
