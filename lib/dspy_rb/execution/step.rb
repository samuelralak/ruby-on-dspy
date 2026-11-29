# frozen_string_literal: true

module DSPyRb
  module Execution
    # A request made from the context in force, its spend and stop taken by the program collecting it.
    class Step
      extend Dry::Initializer

      # The predictor making the request, or the one it evaluates, by which a program holding it names it.
      param :program, Wire::Types.Interface(:component_name).optional, default: proc {}, reader: :private
      option :context, default: proc { Context.current }, reader: :private

      # A predictor's call, its outputs a Prediction; `serve` answers its callbacks, a ReAct's tools. Only this needs an
      # LM: an evaluate or a metric with none runs as DSPy runs it, on a host's configured LM, else failing where a
      # model is called.
      def call(predictor, inputs, serve: nil)
        raise Error, "no LM: set DSPyRb.config.lm, or pass one to DSPyRb.context" unless lm

        ask(Wire::CallRequest, Wire::Completed, serve:, predictor:, inputs:) do |reply, spend|
          Values::Prediction.of(reply.outputs, spend)
        end
      end

      # A direct call of the LM `lm` describes, its outputs DSPy's list. It names no predictor and takes no adapter; its
      # model call reaches the context's listeners and the spend of the program collecting it.
      def generate(lm, prompt, options)
        ask(Wire::Generate, Wire::Generated, lm:, prompt:, options:) { |reply, _| Values::Types.frozen(reply.outputs) }
      end

      # DSPy's default instruction for a predictor, read back; it needs no LM.
      def described(predictor)
        exchange = Context.ask(Wire::Describe, predictor:)

        raise exchange.error unless exchange.reply.is_a?(Wire::Described)

        exchange.reply.instruction
      end

      # DSPy's own view of a Ruby tool, read back; it needs no LM.
      def tool(description)
        exchange = Context.ask(Wire::DescribeTool, tool: description)

        raise exchange.error unless exchange.reply.is_a?(Wire::ToolDescribed)

        exchange.reply
      end

      # Gives the reply of the kind asked for to the block, with what the request spent; each model call reached the
      # context's listeners as it completed. Another reply's error is raised, or a stop thrown to the outermost program.
      def ask(shape, answer, serve: nil, **fields)
        collector = context.collector

        collector&.stop_if_stopped
        exchange = Context.ask(shape, serve:, **request(shape, fields))
        spend = exchange.spend

        collector&.add(spend)

        return yield(exchange.reply, spend) if exchange.reply.is_a?(answer)

        failed(exchange.error, collector)
      end

      private

      # The settings in force that `shape` takes, under the fields given.
      def request(shape, fields)
        settings = {
          component: program && context.collector&.name(program),
          lm:,
          adapter: context.adapter || DSPyRb.config.adapter
        }

        settings.slice(*shape.attribute_names).merge(fields).compact
      end

      # The description of the LM in force, which a request names.
      def lm
        (context.lm || DSPyRb.config.lm)&.description
      end

      def failed(error, collector)
        return collector.stop(error) if collector && error.is_a?(Stopped)

        raise error
      end
    end
  end
end
