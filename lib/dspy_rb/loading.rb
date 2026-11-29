# frozen_string_literal: true

module DSPyRb
  # DSPy's own datasets as Dataset's factories, each loaded in Python by DSPy's class of that name: Dataset.gsm8k.
  module Loading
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

    # Each option as DSPy takes it; nil leaves DSPy's default.
    def loaded(name, options = {})
      keys = options[:input_keys]&.map(&:to_s)

      Execution::DataCode.new.load(Wire::DSPyDataset.new({ name:, **options, input_keys: keys }.compact))
    end
  end
end
