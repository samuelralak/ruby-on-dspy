# frozen_string_literal: true

module DSPyRb
  module Execution
    # DSPy's own data code, asked from the context in force: the rows it loads, and the orders Python's random gives.
    class DataCode
      # A dataset's splits as a Dataset, a Hugging Face dataset's by name, or the one list of Examples DSPy gave.
      def load(source)
        exchange = Context.ask(Wire::Load, source:)

        raise exchange.error unless exchange.reply.is_a?(Wire::Loaded)

        loaded(source, exchange.reply)
      end

      # The rows in the order Python gives their indices: one list, or a split's train and test.
      def permute(rows, draw, **)
        raise Error, "rows come as an Array, not a #{rows.class}" unless rows.is_a?(::Array)

        exchange = Context.ask(Wire::Permute, draw:, count: rows.size, **)

        raise exchange.error unless exchange.reply.is_a?(Wire::Permuted)

        exchange.reply.parts.map { |part| part.map { rows.fetch(_1) }.freeze }
      end

      private

      def loaded(source, reply)
        return Values::Dataset.of(reply.splits) if source.is_a?(Wire::DSPyDataset)
        return examples(reply.examples) unless reply.splits

        reply.splits.to_h { [_1.name.to_sym, examples(_1.examples)] }.freeze
      end

      def examples(examples)
        examples.map { Values::Example.of(_1) }.freeze
      end
    end
  end
end
