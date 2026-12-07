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
        "Prediction" => Prediction,
        "ToolCalls" => ToolCalls,
        "Noul" => Noul,
        "Score" => Score,
        "Choice" => Choice
      }.freeze

      # A name Python takes for a field or an argument.
      NAME = /\A[A-Za-z_][A-Za-z0-9_]*\z/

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
          fields.each do |name, value|
            # A Prediction answers a yes-or-no output by its name with ? too; true stands for one declared so.
            asked = "#{name}?" if owner == Prediction && ([true, false].include?(value) || value.is_a?(Noul))
            hidden = [name, asked].compact.find { owner.public_method_defined?(_1) }

            next unless hidden

            reader = "DSPyRb::#{owner.name.split("::").last}##{hidden}"

            raise Error, "#{noun} named #{name} would be hidden by #{reader}: #{remedy}"
          end
        end

        # Hashes, arrays and strings copied and frozen through; any other object kept by reference, as it was given.
        def frozen(value)
          case value
          when History, ToolCalls then value.dup.replace(frozen(value.to_h)).freeze
          when ::Hash then value.to_h { |key, item| [frozen(key), frozen(item)] }.freeze
          when ::Array then value.map { frozen(_1) }.freeze
          when ::String then value.frozen? ? value : value.dup.freeze
          else value
          end
        end

        # A value as it goes back to DSPy, a Prediction as its outputs, DSPy's types in it carried and named.
        def returned(value, place)
          Markers.refuse_marked(value, place)
          key, held = value.is_a?(Prediction) ? [:prediction, value.values] : [:value, value]

          { key => carried(held), typed: typed(held) }.compact
        end

        # Where `value` holds one of DSPy's own types, each by its path of keys and indexes as JSON carries them.
        def typed(value)
          found = paths(value)

          found unless found.empty?
        end

        # `value` as JSON carries it, each medium, decision and Prediction as its fields, every Hash and Array copied.
        def carried(value)
          case value
          when Media, Decision then carried(value.to_h.transform_keys(&:to_s))
          when Prediction then carried(value.values.transform_keys(&:to_s))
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
                   when Prediction then paths(value.values, path)
                   when ::Hash then value.flat_map { |key, item| paths(item, [*path, key.to_s]) }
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

        # A medium or a decision is made of its fields; the others' replace takes the item's text or pairs, as encoded.
        def held(value, type)
          return Prediction.of(value).freeze if type == Prediction

          type < Dry::Struct ? type.new(value).freeze : frozen(type.new.replace(value))
        end
      end
    end
  end
end
