# frozen_string_literal: true

module DSPyRb
  module Execution
    # DSPy's own data code, asked from the context in force: the rows it loads, and the orders Python's random gives.
    class DataCode
      # A dataset's splits as a Dataset, a Hugging Face dataset's by name, or the one list of Examples DSPy gave, from
      # the source `shape` holds of `call`'s arguments.
      def load(shape, fields, call)
        source = sourced(shape, fields, call)
        exchange = Context.ask(Wire::Load, source:)

        raise exchange.error unless exchange.reply.is_a?(Wire::Loaded)

        loaded(source, exchange.reply)
      end

      # The rows in the order Python gives their indices: one list, or a split's train and test.
      def permute(rows, draw, **)
        raise Error, "rows come as an Array, not #{rows.class}" unless rows.is_a?(::Array)

        exchange = Context.ask(Wire::Permute, draw:, count: rows.size, **)

        raise exchange.error unless exchange.reply.is_a?(Wire::Permuted)

        exchange.reply.parts.map { |part| part.map { rows.fetch(_1) }.freeze }
      end

      private

      # An argument the source takes not, or not as given, is refused naming the call and where, never its value.
      def sourced(shape, fields, call)
        shape.new(fields)
      rescue Dry::Struct::Error
        path = Wire::Departure.at(shape, fields)

        raise Error, "#{call} takes no #{path}" unless shape.attribute_names.include?(path[/\A\w+/].to_sym)

        raise Error, "#{call} cannot take #{path} as given"
      end

      def loaded(source, reply)
        return Values::Dataset.of(reply.splits) if source.is_a?(Wire::DSPyDataset)
        return examples(reply.examples) unless reply.splits

        reply.splits.to_h { [_1.name.to_sym, examples(_1.examples)] }.freeze
      end

      # A loader's rows, refusing a column a reader of Example would hide, which the loader's fields: leave out.
      def examples(examples)
        columns = examples.each_with_object({}) { |each, seen| each.record.each_key { seen[_1] = nil } }

        Values::Types.shown(columns, Values::Example, "a loaded column", remedy: "leave it out with fields:")
        examples.map { Values::Example.of(_1) }.freeze
      end
    end
  end
end
