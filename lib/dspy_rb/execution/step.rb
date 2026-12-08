# frozen_string_literal: true

module DSPyRb
  module Execution
    # A request made from the context in force, its spend and stop taken by the program collecting it.
    class Step
      extend Dry::Initializer

      # The predictor making the request, or the one it evaluates, by which a program holding it names it.
      param :program, Wire::Types.Interface(:component_name).optional, default: proc {}, reader: :private

      # DSPy's lm= for a call alone, which it goes to ahead of its predictor's own (dspy/predict/predict.py:159).
      option :lm, Wire::Types.Interface(:description).optional, default: proc {}, reader: :private
      option :context, default: proc { Context.current }, reader: :private

      # Whether `model` is a DummyLM of a list, which asks Ruby for each next answer; one by text asks nothing.
      def self.scripted?(model)
        description = model&.description

        description.is_a?(Wire::DummyLM) && description.answers.is_a?(::Array)
      end

      # Only a predictor's call needs an LM; with none, an evaluate or a metric runs as in DSPy until it calls a model.
      def call(described, inputs, serve: nil, listeners: nil, config: nil, &stream)
        refuse(described, inputs) if described.is_a?(Wire::Predictor)

        config &&= Wire::Departure.taken(Wire::LM::Config, config, "#{program.class.name}#call's config")
        typed = Values::Types.typed(inputs)
        sent = Values::Types.carried(inputs)
        fields = { program: described, inputs: sent, typed:, listeners:, stream:, call_config: config }

        ask(Wire::CallRequest, Wire::Completed, serve:, **fields) do |reply, spend|
          traced(reply, inputs, sent)

          Values::Prediction.completed(reply, spend)
        end
      end

      # A direct call of `model` under the adapter in force, a bad prompt or option refused here, naming `place`.
      def generate(model, prompt, options, place:)
        raise Error, "#{place} takes a prompt of text, not #{Error.class_of(prompt)}" unless prompt.is_a?(::String)

        prompt = Wire::Json.value(prompt, "#{place}'s prompt")
        options = Wire::Departure.taken(Wire::LM::Options, Wire::Json.values(options, place), place)

        ask(Wire::Generate, Wire::Generated, model:, prompt:, options:) { |reply, _| Values::Types.frozen(reply.outputs) }
      end

      # A value DSPy's media constructor made in Python as called, a keyword left nil left out for DSPy's default.
      def made(type, constructor, place, source = nil, **arguments)
        # A path or samples are the argument's own forms, which no DSPy constructor names as a keyword.
        given = { **sourced(source, place), **arguments.slice(:path, :samples) }.compact
        options = Wire::Json.values(arguments.except(:path, :samples).compact, place)
        fields = Context.reply(Wire::Make, Wire::Made, type:, constructor:, options:, **given).fields

        Values::Markers.refuse_marked(fields, "#{place}'s value")
        Values::Types::DSPY_TYPES.fetch(type).new(fields).freeze
      end

      # DSPy's default instruction for a predictor, read back; it needs no LM.
      def described(predictor)
        Context.reply(Wire::Describe, Wire::Described, predictor:).instruction
      end

      # DSPy's own view of a Ruby tool, read back; it needs no LM.
      def tool(description)
        Context.reply(Wire::DescribeTool, Wire::ToolDescribed, tool: description)
      end

      # DSPy's own lm.kwargs of the LM Python builds from `model`, key-like values hidden; it calls no model.
      def kwargs(model)
        read = Context.reply(Wire::DescribeLM, Wire::LMDescribed, lm: model.description).kwargs

        Values::Types.frozen(Secrets.hidden(read))
      end

      # Ruby's own LM a call made here names: its context's, else the configured one outside a callback; else nil.
      def own_lm
        context.lm || configured(:lm)
      end

      # The block takes the reply asked for and the spend; another reply raises its error.
      def ask(shape, answer, serve: nil, model: own_lm, **fields)
        collector = context.collector

        collector&.stop_if_stopped
        exchange = Context.ask(shape, serve: served(scripted(model), serve), **request(shape, model, fields))
        spend = exchange.spend

        collector&.add(spend)

        return yield(exchange.reply, spend) if exchange.reply.is_a?(answer)

        failed(exchange.error, collector)
      end

      private

      # A predictor's inputs, and its call with no LM; a Module's predictors are refused as its forward calls them.
      def refuse(predictor, inputs)
        Inputs.refuse(inputs, "#{program.class.name}#call", predictor)
        raise Error, "no LM: set DSPyRb.config.lm, or pass one to DSPyRb.context" unless called || context.callback
      end

      # The LM a predictor's call goes to: the call's own, the predictor's, else the one in force (predict.py:159).
      def called
        lm || program.lm || own_lm
      end

      # The DummyLM of a list whose script answers the request: the call's own, its predictor's, else the one in force.
      def scripted(model)
        [lm, program&.lm, model].find { Step.scripted?(_1) }
      end

      # A binary String is bytes, as File.binread gives them; any other String is text.
      def sourced(source, place)
        return {} if source.nil?
        raise Error, "#{place} takes a String, not #{Error.class_of(source)}" unless source.is_a?(::String)
        return { bytes: [source].pack("m0") } if source.encoding == Encoding::BINARY
        return { text: Wire::Json.value(source, place) } if source.valid_encoding?

        raise Error, "#{place} takes text in UTF-8, or bytes as a binary String, as File.binread gives them"
      end

      # The settings in force that `shape` takes, under the fields given.
      def request(shape, model, fields)
        settings = {
          component: program && context.collector&.name(program),
          lm: model&.description,
          call_lm: lm&.description,
          adapter: context.adapter || configured(:adapter)
        }

        settings.slice(*shape.attribute_names).merge(fields).compact
      end

      # In a callback none: DSPy's own settings are in force there, which its optimizers set.
      def configured(setting)
        DSPyRb.config[setting] unless context.callback
      end

      # A DummyLM of a list, told by its description, answers its own next callback; any other is `serve`'s.
      def served(model, serve)
        return serve unless Step.scripted?(model)

        lambda do |message|
          return model.next_index if message.is_a?(Wire::NextCall)

          serve ? serve.call(message) : throw(Runtime::Channel::Callback::UNSERVED)
        end
      end

      # DSPy's trace holds a call's own inputs (dspy/predict/predict.py:251), so a callback sends back what changes.
      def traced(reply, inputs, sent)
        context.callback&.gave(reply.id, inputs, sent)
      end

      def failed(error, collector)
        # Kept from within the request, as a nested listener's raise is, not its own end: it stops the program too.
        collector&.hold(error) unless error.is_a?(RequestError)

        raise error
      end
    end
  end
end
