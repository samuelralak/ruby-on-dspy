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
                  "gsm8k_metric"
                )
      attribute? :frac, Types::Number
      attribute? :threshold, Types::Number
      attribute? :decompositional, Types::Strict::Bool

      # Each by DSPy's own name and options (dspy/evaluate/metrics.py:285, 320; evaluate/auto_evaluation.py:50, 109;
      # datasets/gsm8k.py:79); nil leaves DSPy's default.
      def self.answer_exact_match(frac: nil) = built("answer_exact_match", frac:)
      def self.answer_passage_match = built("answer_passage_match")
      def self.semantic_f1(threshold: nil, decompositional: nil) = built("semantic_f1", threshold:, decompositional:)
      def self.complete_and_grounded(threshold: nil) = built("complete_and_grounded", threshold:)
      def self.gsm8k_metric = built("gsm8k_metric")

      def self.built(name, **options) = new(name:, **options.compact)

      private_class_method :built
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
      def self.[](model, api_key_env: nil, **options) = new({ model:, options:, api_key_env: }.compact)

      def self.host(name) = HostLM.new(host: name.to_s)
    end

    # DSPy's chat, JSON or XML adapter with its options.
    class Adapter < Shape
      attribute :kind, Types::Strict::String.enum("chat", "json", "xml")
      attribute :options, Types::Values

      def self.chat(**options) = new(kind: "chat", options:)
      def self.json(**options) = new(kind: "json", options:)
      def self.xml(**options) = new(kind: "xml", options:)
    end
  end
end
