# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's Dataset as loaded: its train, dev and test splits, each its Examples or the error DSPy raised reading it.
    class Dataset < Dry::Struct
      schema schema.strict

      FAILURE = Wire::Types.Instance(Wire::Failure)

      attribute(:splits, Wire::Types::Strict::Hash.constructor { |splits| named(splits, Types::Examples) })
      attribute(:failures, Wire::Types::Strict::Hash.constructor { |failures| named(failures, FAILURE) })

      # Each split by its name, refused by kind alone, its value checked by `type`, frozen through.
      def self.named(splits, type)
        raise Error, "splits come as a Hash, not #{Error.class_of(splits)}" unless splits.is_a?(::Hash)

        Types.frozen(splits.to_h { |name, value| [Wire::Types::Strict::Symbol[name], type[value]] })
      end

      private_class_method :named

      # The splits a load gave, each read or failed, by its name.
      def self.of(splits)
        read, failed = splits.partition(&:examples)

        new(
          splits: read.to_h { [_1.name.to_sym, _1.examples.map { |each| Example.of(each) }] },
          failures: failed.to_h { [_1.name.to_sym, _1.error] }
        )
      end

      def train
        split(:train)
      end

      def dev
        split(:dev)
      end

      def test
        split(:test)
      end

      private

      # A split DSPy could not read raises its error as it is read, as DSPy raises it reading the attribute.
      def split(name)
        raise DSPyError.for(failures.fetch(name), Spend.new) if failures.key?(name)

        splits.fetch(name)
      end
    end
  end
end
