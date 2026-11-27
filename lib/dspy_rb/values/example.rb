# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's Example: its fields in order, and which of them are inputs once with_inputs sets them.
    class Example < Dry::Struct
      schema schema.strict

      # Copied and frozen through, as JSON carries them, so nothing a reader gives can change them.
      attribute(:record, Wire::Types::Strict::Hash.constructor { |record| Example.frozen(record) })
      attribute?(:input_keys, Wire::Types::Strict::Array.constructor { |names| Example.named(names) })

      # DSPy's Example(**fields), as Example[question: "What is 2+2?", answer: "4"].
      def self.[](**fields) = new(record: fields(fields))

      def self.of(wire) = new({ record: fields(wire.record), input_keys: wire.input_keys&.map(&:to_sym) }.compact)

      def self.frozen(record) = Ractor.make_shareable(Wire::Types.values(record), copy: true)

      def self.named(names) = names.map { Wire::Types::Strict::Symbol[_1] }.freeze

      # Fields by name, each refused, by its name alone, when one of these readers would answer for it instead.
      def self.fields(record)
        record.each_key do |name|
          next unless public_method_defined?(name)

          raise ArgumentError, "a field named #{name} would be hidden by DSPyRb::Example##{name}: name it otherwise"
        end
      end

      def wire = Wire::Example.new({ record:, input_keys: input_keys&.map(&:to_s) }.compact)

      # DSPy holds its input keys as a set.
      def with_inputs(*names) = new(input_keys: names.map(&:to_sym).uniq)

      # DSPy's get: nil when absent.
      def [](name) = record[name.to_sym]

      # DSPy's example["k"]: raises when absent, unless given a default as Hash#fetch is.
      def fetch(name, *default, &) = record.fetch(name.to_sym, *default, &)

      def key?(name) = record.key?(name.to_sym)

      def keys(include_dspy: false) = shown(include_dspy).keys

      def values(include_dspy: false) = shown(include_dspy).values

      def items(include_dspy: false) = shown(include_dspy).to_a

      def size = shown(false).size

      # Its input fields, in its own order, keeping its input keys.
      def inputs
        raise Error, "this example's inputs are not set: set them with with_inputs" unless input_keys

        new(record: record.slice(*(record.keys & input_keys)))
      end

      # Every field its inputs do not show, with no input keys.
      def labels
        Example.new(record: record.except(*inputs.keys))
      end

      def copy(**fields) = new(record: record.merge(Example.fields(fields)))

      def without(*names)
        names = names.map(&:to_sym)

        # DSPy's del raises for an absent field.
        record.fetch_values(*names)
        new(record: record.except(*names))
      end

      # DSPy's toDict.
      def to_h = record

      # Dry::Struct's own to_hash reads the struct's attributes through [].
      alias to_hash to_h

      # Its fields alone, never its input keys (dspy/primitives/example.py:164-168).
      def ==(other) = other.is_a?(Example) && record == other.record

      alias eql? ==

      def hash = record.hash

      def respond_to_missing?(name, include_private = false) = record.key?(name) || super

      def method_missing(name, *arguments)
        return record[name] if arguments.empty? && record.key?(name)

        super
      end

      private

      # DSPy hides its own dspy_ fields from its readers (dspy/primitives/example.py:153-154, 170-210).
      def shown(include_dspy) = include_dspy ? record : record.reject { |name, _| name.start_with?("dspy_") }
    end
  end
end
