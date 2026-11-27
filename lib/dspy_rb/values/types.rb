# frozen_string_literal: true

module DSPyRb
  module Values
    # The types that name the gem's values, for each place that takes one, each check made whatever builds the value.
    module Types
      # Examples, as demos and a devset are given.
      Examples = Wire::Types::Strict::Array.constructor { |items| Types.examples(items) }

      # An Example's fields: as JSON carries them, none hidden by its readers, copied and frozen through.
      Record = Wire::Types::Strict::Hash.constructor do |fields|
        Types.frozen(Types.shown(Wire::Types.values(fields), Example, "a field"))
      end

      # A Prediction's outputs: none hidden by its readers, what it owns frozen, any other object kept as given.
      Outputs = Wire::Types::Strict::Hash.constructor do |values|
        Types.frozen(Types.shown(values.transform_keys(&:to_sym), Prediction, "an output"))
      end

      class << self
        # Raised by name and kind alone, never quoting what was given.
        def examples(items)
          raise Error, "examples come as an Array of DSPyRb::Example, not a #{items.class}" unless items.is_a?(::Array)

          stray = items.index { !_1.is_a?(Example) }

          raise Error, "examples come as an Array of DSPyRb::Example: item #{stray} is a #{items[stray].class}" if stray

          items
        end

        # Fields by name, each refused, by its name alone, when a reader of `owner` would answer for it instead.
        def shown(fields, owner, noun)
          fields.each_key do |name|
            next unless owner.public_method_defined?(name)

            reader = "DSPyRb::#{owner.name.split("::").last}##{name}"

            raise Error, "#{noun} named #{name} would be hidden by #{reader}: name it otherwise"
          end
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
      end
    end
  end
end
