# frozen_string_literal: true

module DSPyRb
  # DSPy's DataLoader: its loaders and its sampling, run in Python by DSPy's own code.
  module DataLoader
    class << self
      # A Hugging Face dataset's rows, by split, or as one list when one is named (split:); the arguments and options
      # are load_dataset's own, and a local folder is named in full, since Python's working folder may not be Ruby's.
      # The arguments are refused naming the call, as the wire's own check of them cannot.
      def from_huggingface(dataset_name, *arguments, input_keys: nil, fields: nil, **options)
        dataset_name = File.expand_path(dataset_name) if dataset_name.is_a?(::String) && File.exist?(dataset_name)
        arguments = Wire::Types.json_value(arguments, "DataLoader.from_huggingface's arguments")
        source = { dataset_name:, arguments:, options:, input_keys: names(input_keys), fields: names(fields) }

        Execution::Rows.new.load(Wire::HubDataset, source.compact, "DataLoader.from_huggingface")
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
        unless count.is_a?(::Integer)
          raise Error, "DataLoader.sample takes an Integer count, not #{Error.class_of(count)}"
        end

        Execution::Rows.new.permute(dataset, "sample", k: count).first
      end

      # The rows split as DSPy's train_test_split splits them, seeded by random_state; nil leaves DSPy's default.
      def train_test_split(dataset, train_size: nil, test_size: nil, random_state: nil)
        refuse_split({ train_size:, test_size: }, random_state)

        options = { train_size:, test_size:, random_state: }.compact
        train, test = Execution::Rows.new.permute(dataset, "train_test_split", **options)

        { train:, test: }.freeze
      end

      private

      def file(format, file_path, fields, input_keys)
        source = { format:, file_path:, fields: names(fields), input_keys: names(input_keys) }

        Execution::Rows.new.load(Wire::DataFile, source.compact, "DataLoader.from_#{format}")
      end

      # Names as the wire carries them; anything but an Array is left for the source to refuse.
      def names(given)
        given.is_a?(::Array) ? given.map(&:to_s) : given
      end

      # Each refused by its kind alone; a number DSPy cannot split by is DSPy's own to refuse.
      def refuse_split(sizes, random_state)
        sizes.each do |name, size|
          next if size.nil? || Wire::Types::Number.valid?(size)

          raise Error, "DataLoader.train_test_split takes #{name} as an Integer or a Float, not #{Error.class_of(size)}"
        end

        return if random_state.nil? || random_state.is_a?(::Integer)

        raise Error, "DataLoader.train_test_split takes random_state as an Integer, not #{Error.class_of(random_state)}"
      end
    end
  end
end
