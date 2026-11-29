# frozen_string_literal: true

module DSPyRb
  module Values
    # The types that name the gem's values, for each place that takes one, each check made whatever builds the value.
    module Types
      # Examples, as demos and a devset are given.
      Examples = Wire::Types::Strict::Array.constructor { |items| Types.examples(items) }

      # One of DSPy's own metrics, or its description, or a Ruby one: a method, a Proc, or any object that takes `call`;
      # or none.
      Metric = Wire::Types::Any.constructor { |given| Types.metric(given) }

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

        # Fields by name, each refused, by its name alone, when a reader of `owner` would answer for it instead; the
        # remedy is the caller's, since rows a loader reads cannot be renamed.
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
