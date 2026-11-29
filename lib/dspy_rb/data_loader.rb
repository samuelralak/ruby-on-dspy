# frozen_string_literal: true

module DSPyRb
  # DSPy's DataLoader: its loaders and its sampling, run in Python by DSPy's own code.
  module DataLoader
    class << self
      # A Hugging Face dataset's rows, by split, or as one list when one is named (split:); the arguments and options
      # are load_dataset's own, and a local folder is named in full, since Python's working folder may not be Ruby's.
      def from_huggingface(dataset_name, *arguments, input_keys: nil, fields: nil, **options)
        dataset_name = File.expand_path(dataset_name) if File.exist?(dataset_name)
        source = { dataset_name:, arguments:, options:, input_keys: names(input_keys), fields: names(fields) }

        Execution::DataCode.new.load(Wire::HubDataset.new(source.compact))
      end

      def from_csv(file_path, fields: nil, input_keys: nil)
        file("csv", file_path, fields, input_keys)
      end

      def from_json(file_path, fields: nil, input_keys: nil)
        file("json", file_path, fields, input_keys)
      end

      def from_parquet(file_path, fields: nil, input_keys: nil)
        file("parquet", file_path, fields, input_keys)
      end

      # `count` of the rows, as DSPy's sample(dataset, n) draws them from Python's global random.
      def sample(dataset, count)
        Execution::DataCode.new.permute(dataset, "sample", k: count).first
      end

      # The rows split as DSPy's train_test_split splits them, seeded by random_state; nil leaves DSPy's default.
      def train_test_split(dataset, train_size: nil, test_size: nil, random_state: nil)
        options = { train_size:, test_size:, random_state: }.compact
        train, test = Execution::DataCode.new.permute(dataset, "train_test_split", **options)

        { train:, test: }.freeze
      end

      private

      def file(format, file_path, fields, input_keys)
        source = { format:, file_path:, fields: names(fields), input_keys: names(input_keys) }

        Execution::DataCode.new.load(Wire::DataFile.new(source.compact))
      end

      def names(given)
        given&.map(&:to_s)
      end
    end
  end
end
