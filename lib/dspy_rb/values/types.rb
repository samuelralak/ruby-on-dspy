# frozen_string_literal: true

module DSPyRb
  module Values
    # The types that name the gem's values, for each place that takes one, each check made whatever builds the value.
    module Types
      # Examples, as demos and a devset are given.
      Examples = Wire::Types::Strict::Array.constructor { |items| Types.examples(items) }

      # One of DSPy's metrics or its description, a Ruby one (anything that takes `call`), or none.
      Metric = Wire::Types::Any.constructor { |given| Types.metric(given) }

      # DSPy's own types a value crosses as, by name, each held in Ruby as a class of its own.
      DSPY_TYPES = {
        "Reasoning" => Reasoning,
        "History" => History,
        "Image" => Image,
        "Audio" => Audio,
        "File" => Attachment,
        "Prediction" => Prediction
      }.freeze

      # A name Python takes for a field or an argument.
      NAME = /\A[A-Za-z_][A-Za-z0-9_]*\z/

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

        # Hashes, arrays and strings copied and frozen through; any other object kept by reference, as it was given.
        def frozen(value)
          case value
          when History then History.new.replace(frozen(value.to_h)).freeze
          when ::Hash then value.to_h { |key, item| [frozen(key), frozen(item)] }.freeze
          when ::Array then value.map { frozen(_1) }.freeze
          when ::String then value.frozen? ? value : value.dup.freeze
          else value
          end
        end

        # A value as it goes back to DSPy, a Prediction as its outputs, DSPy's types in it carried and named.
        def returned(value, place)
          refuse_marked(value, place)
          key, held = value.is_a?(Prediction) ? [:prediction, value.to_h] : [:value, value]

          { key => carried(held), typed: typed(held) }.compact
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

        # A key read by its to_s, as Wire::Json writes it; text ASCII can't be found in is left to Wire::Json.
        def marked?(value)
          case value
          when ::String, ::Symbol then value.encoding.ascii_compatible? && MARKERS.any? { value.to_s.include?(_1) }
          when ::Hash then marked?(value.flat_map { |key, item| [key.to_s, item] })
          when ::Array then value.any? { marked?(_1) }
          when Dry::Struct then marked?(value.to_h)
          else false
          end
        end

        # Where `value` holds one of DSPy's own types, each by its path of keys and indexes as JSON carries them.
        def typed(value)
          paths(value).then { _1 unless _1.empty? }
        end

        # `value` as JSON carries it, each medium and Prediction as its fields, every Hash and Array on the way copied.
        def carried(value)
          case value
          when Media, Prediction then carried(value.to_h.transform_keys(&:to_s))
          when ::Hash then value.transform_values { carried(_1) }
          when ::Array then value.map { carried(_1) }
          else value
          end
        end

        # `value` with what each of `types` names held as that type again, every Hash and Array on its path copied.
        def retyped(value, types)
          types.to_a.reduce(value) { |held, each| holding(held, each.path, DSPY_TYPES.fetch(each.type)) }
        end

        private

        # Each of DSPy's own types after those it holds, so each side makes it again from the inside out.
        def paths(value, path = [])
          inside = case value
                   when ::Hash, Prediction then value.to_h.flat_map { |key, item| paths(item, [*path, key.to_s]) }
                   when ::Array then value.each_with_index.flat_map { |item, index| paths(item, [*path, index]) }
                   else []
                   end

          DSPY_TYPES.key(value.class).then { |type| type ? [*inside, Wire::Typed.new(path:, type:)] : inside }
        end

        # Frozen, as History[] and the media constructors make one.
        def holding(value, path, type)
          return held(value, type) if path.empty?

          key, *rest = path

          case value
          when ::Hash then value.to_h { |name, item| [name, name.to_s == key ? holding(item, rest, type) : item] }
          else value.each_with_index.map { |item, index| index == key ? holding(item, rest, type) : item }
          end
        end

        # A medium is made of its fields; the others' own replace takes the item's text or pairs, keeping its encoding.
        def held(value, type)
          return Prediction.of(value).freeze if type == Prediction

          type < Media ? type.new(value).freeze : frozen(type.new.replace(value))
        end
      end
    end
  end
end
