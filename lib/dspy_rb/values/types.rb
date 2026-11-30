# frozen_string_literal: true

module DSPyRb
  module Values
    # The types that name the gem's values, for each place that takes one, each check made whatever builds the value.
    module Types
      # Examples, as demos and a devset are given.
      Examples = Wire::Types::Strict::Array.constructor { |items| Types.examples(items) }

      # One of DSPy's metrics or its description, a Ruby one (anything that takes `call`), or none.
      Metric = Wire::Types::Any.constructor { |given| Types.metric(given) }

      # The inputs DSPy takes from a call as its own options (dspy/predict/predict.py:154-160).
      RESERVED = %w[config demos lm signature new_signature].freeze

      # ReAct's two more (dspy/predict/react.py:140-141); a Predict's history is an input like any other.
      REACT_RESERVED = [*RESERVED, "max_iters", "history"].freeze

      class << self
        # Raised by name and kind alone, never quoting what was given.
        def examples(items)
          unless items.is_a?(::Array)
            raise Error, "examples come as an Array of DSPyRb::Example, not #{Error.class_of(items)}"
          end

          stray = items.index { !_1.is_a?(Example) }

          return items unless stray

          raise Error, "examples come as an Array of DSPyRb::Example: item #{stray} is #{Error.class_of(items[stray])}"
        end

        # Any other object refused by its class alone.
        def metric(given)
          return given if given.nil? || given.is_a?(Wire::Metric) || given.respond_to?(:call)

          raise Error, "a metric takes call: #{Error.class_of(given)} does not"
        end

        # Each field refused, by name alone, when a reader of `owner` would hide it; the caller gives the remedy.
        def shown(fields, owner, noun, remedy: "name it otherwise")
          fields.each_key do |name|
            next unless owner.public_method_defined?(name)

            reader = "DSPyRb::#{owner.name.split("::").last}##{name}"

            raise Error, "#{noun} named #{name} would be hidden by #{reader}: #{remedy}"
          end
        end

        # The first of `inputs` a predictor of `kind` has DSPy take as its own, refused at `place` before it is sent.
        def refuse_reserved(inputs, place, kind = nil)
          refuse_predicted(inputs, place)

          name = inputs.keys.map(&:to_s).find { (kind == "react" ? REACT_RESERVED : RESERVED).include?(_1) }

          return unless name

          settings = " for a call's LM settings; for one call, give them to a copy of the LM: " \
                     "DSPyRb.context(lm: DSPyRb.lm.copy(temperature: 1.0)) { ... }"

          raise Error, "#{place} takes no input named #{name}: DSPy reserves that name#{settings if name == "config"}"
        end

        # Hashes, arrays and strings copied and frozen through; any other object kept by reference, as it was given.
        def frozen(value)
          case value
          when ::Hash then value.to_h { |key, item| [frozen(key), frozen(item)] }.freeze
          when ::Array then value.map { frozen(_1) }.freeze
          when ::String then value.frozen? ? value : value.dup.freeze
          else value
          end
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
      end
    end
  end
end
