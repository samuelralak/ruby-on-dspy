# frozen_string_literal: true

module DSPyRb
  module Wire
    # A signature's field, with its type and description only when given.
    class Field < Shape
      attribute :name, Types::Name
      attribute :role, Types::Strict::String.enum("input", "output")
      attribute? :type, Types::Name
      attribute? :desc, Types::Text
    end

    # One argument of a Ruby tool, with its type and description only when given.
    class ToolArg < Shape
      attribute :name, Types::Name
      attribute? :type, Types::Name
      attribute? :desc, Types::Text
      attribute :required, Types::Strict::Bool

      # Left out for nil, which an argument that is not required defaults to when it declares none.
      attribute? :default, Types::JsonValue
    end

    # A Ruby tool, for Python's stand-in that DSPy reads as it reads a function.
    class Tool < Shape
      attribute :name, Types::Name
      attribute? :desc, Types::Text
      attribute :args, Types::Strict::Array.of(ToolArg)
    end

    # A predictor as DSPy builds it.
    class Predictor < Shape
      attribute :kind, Types::Strict::String.enum("predict", "chain_of_thought", "react")
      attribute :fields, Types::Strict::Array.of(Field)
      attribute? :reasoning, Types::Strict::String.enum("written")
      attribute? :instructions, Types::Text
      attribute? :demos, Types::Strict::Array.of(Example)

      # A ReAct's tools, its turn budget, and the signature's own instructions, which ReAct writes into its text.
      attribute? :tools, Types::Strict::Array.of(Tool)
      attribute? :max_iters, Types::Count
      attribute? :task, Types::Text
    end

    # DSPyRb::Metric: one of DSPy's own metrics, run in Python, with the options DSPy takes for it.
    class Metric < Shape
      attribute :name,
                Types::Strict::String.enum(
                  "answer_exact_match",
                  "answer_passage_match",
                  "semantic_f1",
                  "complete_and_grounded",
                  "gsm8k_metric",
                  "math_metric"
                )
      attribute? :frac, Types::Number
      attribute? :threshold, Types::Number
      attribute? :decompositional, Types::Strict::Bool

      # DSPy's own, by its name and options (dspy/evaluate/metrics.py:285); nil leaves DSPy's default.
      def self.answer_exact_match(frac: nil)
        built("answer_exact_match", frac:)
      end

      # DSPy's own, by its name (dspy/evaluate/metrics.py:320).
      def self.answer_passage_match
        built("answer_passage_match")
      end

      # DSPy's SemanticF1, by its options (dspy/evaluate/auto_evaluation.py:50); nil leaves DSPy's default.
      def self.semantic_f1(threshold: nil, decompositional: nil)
        built("semantic_f1", threshold:, decompositional:)
      end

      # DSPy's CompleteAndGrounded, by its options (dspy/evaluate/auto_evaluation.py:109); nil leaves DSPy's default.
      def self.complete_and_grounded(threshold: nil)
        built("complete_and_grounded", threshold:)
      end

      # DSPy's own, by its name (dspy/datasets/gsm8k.py:79).
      def self.gsm8k_metric
        built("gsm8k_metric")
      end

      # MATH's own metric (dspy/datasets/math.py:27-33).
      def self.math_metric
        built("math_metric")
      end

      def self.built(name, **options)
        Departure.taken(self, { name:, **options.compact }, "DSPyRb::Metric.#{name}")
      end

      private_class_method :built
    end

    # One of DSPy's own datasets (dspy/datasets/), by its class's name in snake case, with the options its class takes:
    # DSPy's Dataset's (dataset.py:12-20), HotPotQA's and Colors' own, and MATH's subset; nil leaves DSPy's default.
    class DSPyDataset < Shape
      attribute :name, Types::Strict::String.enum("hot_pot_qa", "gsm8k", "math", "colors")
      attribute? :train_seed, Types::Strict::Integer
      attribute? :train_size, Types::Strict::Integer
      attribute? :eval_seed, Types::Strict::Integer
      attribute? :dev_size, Types::Strict::Integer
      attribute? :test_size, Types::Strict::Integer
      attribute? :input_keys, Types::Strict::Array.of(Types::Name)
      attribute? :only_hard_examples, Types::Strict::Bool
      attribute? :keep_details, Types::Strict::Bool | Types::Text
      attribute? :unofficial_dev, Types::Strict::Bool
      attribute? :sort_by_suffix, Types::Strict::Bool
      attribute? :subset, Types::Name
    end

    # A dataset DSPy's DataLoader loads through Hugging Face's load_dataset (dspy/datasets/dataloader.py:16-61), with
    # load_dataset's own arguments and options, and the fields and input keys DSPy gives each Example.
    class HubDataset < Shape
      attribute :dataset_name, Types::Name
      attribute :arguments, Types::Strict::Array.of(Types::JsonValue)
      attribute :options, Types::Values
      attribute? :fields, Types::Strict::Array.of(Types::Name)
      attribute? :input_keys, Types::Strict::Array.of(Types::Name)
    end

    # A file DSPy's DataLoader reads (dspy/datasets/dataloader.py:63-121), with the fields and input keys it keeps.
    class DataFile < Shape
      attribute :format, Types::Strict::String.enum("csv", "json", "parquet")
      attribute :file_path, Types::Path
      attribute? :fields, Types::Strict::Array.of(Types::Name)
      attribute? :input_keys, Types::Strict::Array.of(Types::Name)
    end

    # A Ruby metric, by the name DSPy shows for it.
    class RubyMetric < Shape
      attribute :ruby, Types::Name
    end

    # A Ruby program DSPy calls back, by its class's name.
    class RubyProgram < Shape
      attribute :ruby, Types::Name
    end

    # A host's own LM, by the name it serves it under.
    class HostLM < Shape
      attribute :host, Types::Name
    end

    # DSPyRb::LM: a model, DSPy's open option set, and the variable naming its key.
    class LM < Shape
      # No key travels in a request: Python reads it from its own environment.
      REFUSED = "api_key: is refused: set the key in DSPyRb.config.env, under the provider's own variable or the " \
                "one api_key_env: names"

      # Refused here, never repeating the key; the constraint carries the same rule into wire.json for Python.
      Options = Types::Values.constructor { |options| options.key?(:api_key) ? raise(Error, REFUSED) : options }
                             .constrained(excludes: :api_key)

      attribute :model, Types::Name
      attribute :options, Options
      attribute? :api_key_env, Types::Name

      # As DSPyRb::LM["openai/gpt-4.1-mini", temperature: 1.0].
      def self.[](model, api_key_env: nil, **options)
        Departure.taken(self, { model:, options:, api_key_env: }.compact, "DSPyRb::LM")
      end

      def self.host(name)
        Departure.taken(HostLM, { host: name.to_s }, "DSPyRb::LM.host")
      end
    end

    # DSPy's chat, JSON or XML adapter with its options.
    class Adapter < Shape
      attribute :kind, Types::Strict::String.enum("chat", "json", "xml")
      attribute :options, Types::Values

      def self.chat(**options)
        new(kind: "chat", options:)
      end

      def self.json(**options)
        new(kind: "json", options:)
      end

      def self.xml(**options)
        new(kind: "xml", options:)
      end
    end
  end
end
