# frozen_string_literal: true

module DSPyRb
  # DSPy's own datasets, each loaded in Python by DSPy's class of that name as a Values::Dataset: Dataset.gsm8k.
  module Dataset
    class << self
      # DSPy's HotPotQA, with its own options and its Dataset's (train_seed:, train_size:, dev_size:, ...).
      def hot_pot_qa(**options)
        loaded("hot_pot_qa", options)
      end

      def gsm8k
        loaded("gsm8k")
      end

      # DSPy's MATH, of one subset of the benchmark.
      def math(subset:)
        loaded("math", { subset: })
      end

      # DSPy's Colors, which needs no download, with its own option and its Dataset's.
      def colors(**options)
        loaded("colors", options)
      end

      private

      # Each option as DSPy takes it; nil leaves DSPy's default. The name is the loader's, never an option's.
      def loaded(name, options = {})
        raise Error, "Dataset.#{name} takes no name" if options.key?(:name)

        keys = options[:input_keys]
        fields = { **options, name:, input_keys: keys.is_a?(::Array) ? keys.map(&:to_s) : keys }

        Execution::Rows.new.load(Wire::DSPyDataset, fields.compact, "Dataset.#{name}")
      end
    end
  end
end
