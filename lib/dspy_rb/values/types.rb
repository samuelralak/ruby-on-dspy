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

      # DSPy's own types a value crosses as, by name, each held in Ruby as a class of its own.
      DSPY_TYPES = { "Reasoning" => Reasoning, "History" => History }.freeze

      # DSPy's custom-type markers (dspy/adapters/types/base_type.py:15-16), which DSPy reserves for its own types.
      MARKERS = %w[<<CUSTOM-TYPE-START-IDENTIFIER>> <<CUSTOM-TYPE-END-IDENTIFIER>>].freeze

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
          refuse_marked(inputs, "#{place}'s input")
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
          when History then History[frozen(value.to_h)].freeze
          when ::Hash then value.to_h { |key, item| [frozen(key), frozen(item)] }.freeze
          when ::Array then value.map { frozen(_1) }.freeze
          when ::String then value.frozen? ? value : value.dup.freeze
          else value
          end
        end

        # A value as it goes back to DSPy: a Prediction as its outputs, naming where they hold DSPy's types.
        def returned(value, place)
          refuse_marked(value, place)
          value.is_a?(Prediction) ? { prediction: value.to_h, typed: typed(value.to_h) }.compact : { value: }
        end

        # `value`, refused at `place` alone when its text holds DSPy's markers, which the refusal never quotes.
        def refuse_marked(value, place)
          return value unless marked?(value)

          raise Error, marked(place)
        end

        def marked(place)
          "#{place} holds DSPy's custom-type markers, which DSPy reserves for its own types: " \
            "remove the markers from the text"
        end

        # Text in an encoding ASCII can't be found in is left to Wire::Json, which refuses it.
        def marked?(value)
          case value
          when ::String, ::Symbol then value.encoding.ascii_compatible? && MARKERS.any? { value.to_s.include?(_1) }
          when ::Hash, ::Array then value.to_a.any? { marked?(_1) }
          when Dry::Struct then marked?(value.to_h)
          else false
          end
        end

        # Where `value` holds one of DSPy's own types, each by its path of keys and indexes as JSON carries them.
        def typed(value)
          found = paths(value)

          found unless found.empty?
        end

        # `value` with what each of `types` names held as that type again, every Hash and Array on its path copied.
        def retyped(value, types)
          types.to_a.reduce(value) { |held, each| holding(held, each.path, DSPY_TYPES.fetch(each.type)) }
        end

        private

        def paths(value, path = [])
          type = DSPY_TYPES.key(value.class)

          return [Wire::Typed.new(path:, type:)] if type

          case value
          when ::Hash then value.flat_map { |key, item| paths(item, [*path, key.to_s]) }
          when ::Array then value.each_with_index.flat_map { |item, index| paths(item, [*path, index]) }
          else []
          end
        end

        # Both types' own replace takes the item's text or pairs, keeping its encoding.
        def holding(value, path, type)
          return type.new.replace(value) if path.empty?

          key, *rest = path

          case value
          when ::Hash then value.to_h { |name, item| [name, name.to_s == key ? holding(item, rest, type) : item] }
          else value.each_with_index.map { |item, index| index == key ? holding(item, rest, type) : item }
          end
        end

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
