# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's Example: its fields in order, and which of them are inputs once with_inputs sets them.
    class Example < Wire::Structure
      named_in "DSPyRb"

      attribute(:record, Wire::Types::Strict::Hash.constructor { |fields| recorded(fields) })
      attribute?(:input_keys, Wire::Types::Strict::Array.constructor { |names| named(names) })

      # DSPy's Example(**fields), as Example[question: "What is 2+2?", answer: "4"].
      def self.[](**fields)
        new(record: fields)
      end

      def self.of(wire)
        new({ record: Types.retyped(wire.record, wire.typed), input_keys: wire.input_keys&.map(&:to_sym) }.compact)
      end

      # Its fields as JSON carries them, DSPy's own types kept, none hidden by its readers, copied and frozen through.
      def self.recorded(fields)
        typed = Types.typed(fields)
        values = Markers.refuse_marked(Wire::Json.values(Types.carried(fields)), "an example")

        Types.frozen(Types.shown(Types.retyped(values, typed), Example, "a field"))
      end

      def self.named(names)
        names.map { Wire::Types::Strict::Symbol[_1] }.freeze
      end

      private_class_method :recorded, :named

      def wire
        fields = { record: Types.carried(record), input_keys: input_keys&.map(&:to_s), typed: Types.typed(record) }

        Wire::Example.new(fields.compact)
      end

      # DSPy holds its input keys as a set; each is refused, by its class alone, as a field's name is.
      def with_inputs(*names)
        new(input_keys: Wire::Json.keyed(names.to_h { [_1, true] }).keys)
      end

      # DSPy's get: nil when absent.
      def [](name)
        record[name.to_sym]
      end

      # DSPy's example["k"]: raises when absent, unless given a default as Hash#fetch is.
      def fetch(name, *default, &)
        record.fetch(name.to_sym, *default, &)
      end

      def key?(name)
        record.key?(name.to_sym)
      end

      def keys(include_dspy: false)
        shown(include_dspy).keys
      end

      def values(include_dspy: false)
        shown(include_dspy).values
      end

      def items(include_dspy: false)
        shown(include_dspy).to_a
      end

      def size
        shown(false).size
      end

      # Its input fields, in its own order, keeping its input keys.
      def inputs
        raise Error, "this example's inputs are not set: set them with with_inputs" unless input_keys

        new(record: record.slice(*(record.keys & input_keys)))
      end

      # Every field its inputs do not show, with no input keys.
      def labels
        Example.new(record: record.except(*inputs.keys))
      end

      def copy(**fields)
        new(record: record.merge(fields))
      end

      def without(*names)
        names = names.map(&:to_sym)

        # DSPy's del raises for an absent field.
        record.fetch_values(*names)
        new(record: record.except(*names))
      end

      # DSPy's toDict: each record as its fields' Hash.
      def to_h
        Record.dumped(record)
      end

      # Its fields as held, as DSPy's ** reads them.
      alias to_hash record

      # Its fields as ** gives them, and its record and set input keys where a pattern names them; **rest names none.
      def deconstruct_keys(keys)
        named = keys ? { record:, input_keys: }.compact.slice(*keys) : {}

        { **record, **named }
      end

      # Its fields alone, never its input keys (dspy/primitives/example.py:164-168).
      def ==(other)
        other.is_a?(Example) && record == other.record
      end

      alias eql? ==

      def hash
        record.hash
      end

      def respond_to_missing?(name, include_private = false)
        record.key?(name) || super
      end

      def method_missing(name, *arguments)
        return record[name] if arguments.empty? && record.key?(name)

        super
      end

      private

      # DSPy hides its own dspy_ fields from its readers (dspy/primitives/example.py:153-154, 170-210).
      def shown(include_dspy)
        include_dspy ? record : record.reject { |name, _| name.start_with?("dspy_") }
      end
    end
  end
end
