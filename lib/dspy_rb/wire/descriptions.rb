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
    end

    # An LM as it travels: a model, DSPy's options, and the variable naming its key.
    class LM < Shape
      attribute :model, Types::Name
      attribute :options, Types::Values
      attribute? :api_key_env, Types::Name
    end

    # A host's own LM, by the name it serves it under.
    class HostLM < Shape
      attribute :host, Types::Name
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
