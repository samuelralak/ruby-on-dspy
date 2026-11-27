# frozen_string_literal: true

module DSPyRb
  module Execution
    # One predictor's call: its request from the context in force, and what its exchange comes to.
    class Step
      extend Dry::Initializer

      # The predictor making the call, by which a program names it.
      param :program, Wire::Types.Interface(:component_name), reader: :private
      param :predictor, Wire::Types.Instance(Wire::Predictor), reader: :private
      option :context, default: proc { Context.current }, reader: :private

      def call(inputs)
        context.collector&.stop_if_stopped

        outcome(Context.ask(Wire::CallRequest, **request(inputs)))
      end

      # DSPy's default instruction for the predictor, read back.
      def described
        exchange = Context.ask(Wire::Describe, predictor:)

        raise exchange.error unless exchange.reply.is_a?(Wire::Described)

        exchange.reply.instruction
      end

      private

      def request(inputs)
        lm = context.lm || DSPyRb.config.lm

        raise Error, "no LM: set DSPyRb.config.lm, or pass one to DSPyRb.context" unless lm

        {
          predictor:,
          component: context.collector&.name(program),
          lm:,
          adapter: context.adapter || DSPyRb.config.adapter,
          inputs:
        }.compact
      end

      # Each model call reached the context's listeners as it completed; a failed or stopped call's spend counts too.
      def outcome(exchange)
        spend = exchange.spend
        collector = context.collector

        collector&.add(spend) if spend

        return Values::Prediction.new(values: exchange.reply.outputs, spend:) if exchange.reply.is_a?(Wire::Completed)

        error = exchange.error

        return collector.stop(error) if collector && error.is_a?(Stopped)

        raise error
      end
    end
  end
end
