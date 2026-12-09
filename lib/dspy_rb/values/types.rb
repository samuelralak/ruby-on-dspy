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

        # Each field refused, by name alone, when a reader of `owner` would hide it, or one `asked` by its name with ?.
        def shown(fields, owner, noun, remedy: "name it otherwise", asked: [])
          fields.each_key do |name|
            hidden = [name, ("#{name}?" if asked.include?(name))].compact.find { owner.public_method_defined?(_1) }

            next unless hidden

            raise Error, "#{noun} named #{name} would be hidden by #{owner.shown_name}##{hidden}: #{remedy}"
          end
        end

        # Hashes, arrays, strings, records and DSPy's own Hashes copied and frozen through; any other object as given.
        def frozen(value)
          case value
          when History, ToolCalls, Record then Ractor.make_shareable(value, copy: true)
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

        # `value` as JSON carries it, each model and Prediction as its fields in order, every Hash and Array copied.
        def carried(value)
          case value
          when Model then carried((value.class.attribute_names & value.attributes.keys).to_h { [_1.to_s, value[_1]] })
          when Prediction then carried(value.values.transform_keys(&:to_s))
          when ::Hash then value.transform_values { carried(_1) }
          when ::Array then value.map { carried(_1) }
          else value
          end
        end

        # `value` with what each of `types` names held as that type again, every Hash and Array on its path copied.
        def retyped(value, types)
          types.to_a.reduce(value) { |held, each| holding(held, each.path, each) }
        end

        private

        # Each of DSPy's own types after those it holds, so each side makes it again from the inside out.
        def paths(value, path = [])
          inside = case value
                   when Prediction then paths(value.values, path)
                   when Record then paths(value.attributes, path)
                   when ::Hash then value.flat_map { |key, item| paths(item, [*path, key.to_s]) }
                   when ::Array then value.each_with_index.flat_map { |item, index| paths(item, [*path, index]) }
                   else []
                   end

          [*inside, *marked(value, path)]
        end

        # One of DSPy's own types by its name, a record by its Ruby class's too; none for any other value.
        def marked(value, path)
          return [Wire::Typed.new(path:, type: "Record", ruby: value.class.name)] if value.is_a?(Record)

          DSPY_TYPES.key(value.class).then { |type| type ? [Wire::Typed.new(path:, type:)] : [] }
        end

        # Frozen, as History[] and the media constructors make one.
        def holding(value, path, mark)
          return held(value, mark) if path.empty?

          key, *rest = path

          case value
          when ::Hash then value.to_h { |name, item| [name, name.to_s == key ? holding(item, rest, mark) : item] }
          else value.each_with_index.map { |item, index| index == key ? holding(item, rest, mark) : item }
          end
        end

        # A medium or a decision is made of its fields; the others' replace takes the item's text or pairs, as encoded.
        def held(value, mark)
          # DSPy's own type by its name, else the record class the mark names.
          type = DSPY_TYPES.fetch(mark.type) { Record.class_named(mark.ruby) }

          return Prediction.of(value).freeze if type == Prediction

          # Frozen where the gem freezes every value, never in a Ruby tool's arguments.
          return type.new(value) if type < Record

          type < Dry::Struct ? type.new(value).freeze : frozen(type.new.replace(value))
        end
      end
    end
  end
end
