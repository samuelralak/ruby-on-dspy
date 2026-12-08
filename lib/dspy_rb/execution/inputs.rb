# frozen_string_literal: true

module DSPyRb
  module Execution
    # A predictor's inputs, each refused at the place they were given, before anything is sent.
    module Inputs
      # The inputs DSPy takes from a call as its own options (dspy/predict/predict.py:154-160).
      RESERVED = %w[config demos lm signature new_signature].freeze

      # ReAct's two more (dspy/predict/react.py:140-141); a Predict's history is an input like any other.
      REACT_RESERVED = [*RESERVED, "max_iters", "history"].freeze

      class << self
        # Names DSPy reserves, then the messages of the History DSPy makes turns of (dspy/adapters/base.py:542-546).
        def refuse(inputs, place, predictor)
          refuse_reserved(inputs, place, predictor.kind)

          field = turned(predictor)
          name, given = inputs.find { |key, _| key.to_s == field }

          return if name.nil?

          at = "#{place}'s input #{name}"

          refuse_unfielded(historied(given, at), at, kept(predictor, field))
        end

        # The first of `inputs` a predictor of `kind` has DSPy take as its own, refused at `place` before it is sent.
        def refuse_reserved(inputs, place, kind = nil)
          Values::Markers.refuse_marked(inputs, "#{place}'s input")
          refuse_predicted(inputs, place)

          name = inputs.keys.map(&:to_s).find { (kind == "react" ? REACT_RESERVED : RESERVED).include?(_1) }

          return unless name

          settings = " for a call's LM settings; for one call, give them to a copy of the LM: " \
                     "DSPyRb.context(lm: DSPyRb.lm.copy(temperature: 1.0)) { ... }"

          raise Error, "#{place} takes no input named #{name}: DSPy reserves that name#{settings if name == "config"}"
        end

        private

        def refuse_predicted(inputs, place)
          return unless inputs.any? { |name, value| name.to_s == "prediction" && predicted?(value) }

          raise Error, "#{place} takes no prediction of type content: DSPy would take it as predicted-outputs settings"
        end

        # A dict of predicted outputs, which DSPy moves into the call's settings (dspy/predict/predict.py:186-195).
        def predicted?(value)
          shaped = value.is_a?(::Hash) ? value.transform_keys(&:to_s) : {}

          shaped["type"] == "content" && shaped.key?("content")
        end

        # The first input typed exactly History; a ReAct retypes its inputs (dspy/predict/react.py:107-113).
        def turned(predictor)
          field = predictor.fields.find { _1.role == "input" && _1.type == "dspy.History" }

          field.name unless field.nil? || predictor.kind == "react"
        end

        # Every other field, and a ChainOfThought's reasoning.
        def kept(predictor, history)
          reasoning = predictor.kind == "chain_of_thought" ? ["reasoning"] : []

          (predictor.fields.map(&:name) - [history]) | reasoning
        end

        # Frozen with its one key, as History[] and DSPy's replies make one; made again, as a hand-filled one may err.
        def historied(given, at)
          if given.is_a?(Values::History) && given.frozen? && given.keys == ["messages"]
            return Values::History[messages: given.messages]
          end

          made = given.is_a?(Values::History) ? "one made otherwise" : Error.class_of(given)

          raise Error,
                "#{at} takes a DSPyRb::History, not #{made}: make one with DSPyRb::History[messages: [...]], with no " \
                "messages for no earlier turns"
        end

        # DSPy shows the first value holding tool calls and results, by any key (adapters/types/history.py:119-187).
        def refuse_unfielded(history, at, kept)
          history.messages.each_with_index do |message, index|
            name, calls = message.find { |_, value| value.is_a?(::Hash) && value.key?("tool_calls") }
            shown = calls&.dig("tool_call_results") ? [name] : []
            key = (message.keys - shown).find { !kept.include?(_1) }

            raise Error, unfielded("#{at}.messages[#{index}]", key, kept) if key
          end
        end

        # Only a name is quoted, as another key may be any text.
        def unfielded(at, key, kept)
          named = Wire::Types::Identifier.valid?(key) ? "the key #{key}" : "a key that is not a name"
          fields = [kept[0...-1].join(", "), *kept.last].reject(&:empty?).join(" or ")

          "#{at} has #{named}, which names no field a message can hold: key each message by #{fields}"
        end
      end
    end
  end
end
