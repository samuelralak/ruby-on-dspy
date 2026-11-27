# frozen_string_literal: true

module DSPyRb
  module Values
    # The types that name the gem's values, for each place that takes one.
    module Types
      # Examples, as demos and a devset are given.
      Examples = Wire::Types::Strict::Array.of(Wire::Types.Instance(Example))

      # The Examples given for `place`, refused by that name alone, never quoting what was given.
      def self.examples(items, place)
        Examples.call(items) { raise ArgumentError, "#{place} an Array of DSPyRb::Example" }
      end
    end
  end
end
