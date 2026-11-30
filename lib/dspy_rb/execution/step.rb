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
        raise Error, "no LM: set DSPyRb.config.lm, or pass one to DSPyRb.context" unless in_force

        ask(Wire::CallRequest, Wire::Completed, serve:, predictor:, inputs:) do |reply, spend|
          Values::Prediction.of(reply.outputs, spend)
        end
      end

      # A direct call of `model`, an LM or a DummyLM, its outputs DSPy's list. It names no predictor, and runs under the
      # adapter in force; its model call reaches the context's listeners and the spend of the program collecting it. Its
      # prompt and options are refused before any Python starts, naming `place`, the call they were given to.
      def generate(model, prompt, options, place:)
        raise Error, "#{place} takes a prompt of text, not #{Error.class_of(prompt)}" unless prompt.is_a?(::String)

        prompt = Wire::Types.json_value(prompt, "#{place}'s prompt")
        options = Wire::Departure.taken(Wire::LM::Options, Wire::Types.values(options, place), place)

        ask(Wire::Generate, Wire::Generated, model:, prompt:, options:) { |reply, _| Values::Types.frozen(reply.outputs) }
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
      # The request names `model`, the one in force unless given.
      def ask(shape, answer, serve: nil, model: in_force, **fields)
        collector = context.collector

        collector&.stop_if_stopped
        exchange = Context.ask(shape, serve: served(model, serve), **request(shape, model, fields))
        spend = exchange.spend

        collector&.add(spend)

        return yield(exchange.reply, spend) if exchange.reply.is_a?(answer)

        failed(exchange.error, collector)
      end

      private

      # The settings in force that `shape` takes, under the fields given.
      def request(shape, model, fields)
        settings = {
          component: program && context.collector&.name(program),
          lm: model&.description,
          adapter: context.adapter || DSPyRb.config.adapter
        }

        settings.slice(*shape.attribute_names).merge(fields).compact
      end

      # The model in force, an LM or a DummyLM, which a request names by its description.
      def in_force
        context.lm || DSPyRb.config.lm
      end

      # A DummyLM gives the index of its own next answer, told by its description, since no class of the API is named
      # here; any other callback is `serve`'s, the caller's, and with none Callback refuses it as it refuses any.
      def served(model, serve)
        return serve unless model&.description.is_a?(Wire::DummyLM)

        lambda do |message|
          return model.next_index if message.is_a?(Wire::NextCall)

          serve ? serve.call(message) : throw(Runtime::Channel::Callback::UNSERVED)
        end
      end

      def failed(error, collector)
        return collector.stop(error) if collector && error.is_a?(Stopped)

        # Kept from within the request, as a nested listener's raise is, not its own end: it stops the program too.
        collector&.hold(error) unless error.is_a?(RequestError)

        raise error
      end
    end
  end
end
