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

    # A predictor as DSPy builds it.
    class Predictor < Shape
      attribute :kind, Types::Strict::String.enum("predict", "chain_of_thought")
      attribute :fields, Types::Strict::Array.of(Field)
      attribute? :reasoning, Types::Strict::String.enum("written")
      attribute? :instructions, Types::Text
      attribute? :demos, Types::Strict::Array.of(Example)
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
