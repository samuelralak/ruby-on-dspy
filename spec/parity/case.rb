# frozen_string_literal: true

# The parity harness: each case a Ruby program and its hand-written Python DSPy, run alike on the stand-in provider.
module Parity
  Types = Dry.Types(default: :strict)

  # One call: its inputs, and the texts applied to the program first, by predictor name.
  class Run < Dry::Struct
    schema schema.strict

    attribute :inputs, Types::Hash
    attribute? :texts, Types::Hash.map(Types::String, Types::String)
  end

  # A mistake the harness must catch: the case's own data, with the reference or one setting changed, and the first way
  # its run must differ from the case's, so a control broken some other way fails.
  class Control < Dry::Struct
    schema schema.strict

    attribute :name, Types::String
    attribute :differs, Types::String.default("sent other bodies")
    attribute? :reference, Types::String
    attribute? :adapter, Types.Instance(DSPyRb::Wire::Adapter)
    attribute? :options, Types::Hash
    attribute? :api_key_env, Types::String.optional
    attribute? :runs, Types::Array.of(Run)

    # The start of the warning DSPy logs running its reference, which it checks; none is logged otherwise.
    attribute? :warns, Types::String
  end

  # A Ruby program, the name of its reference in python/parity/reference.py, and how to run both.
  class Case < Dry::Struct
    schema schema.strict

    attribute :name, Types::String
    attribute :reference, Types::String
    attribute :program, Types.Interface(:call)
    attribute :runs, Types::Array.of(Run)
    attribute :script, Types::Array.of(Types::Hash).default([].freeze)
    attribute :model, Types::String.default("openai/gpt-4.1-mini")
    attribute :options, Types::Hash.default({ model_type: "chat" }.freeze)
    attribute? :api_key_env, Types::String

    # None leaves DSPy's implicit adapter.
    attribute? :adapter, Types.Instance(DSPyRb::Wire::Adapter)
    attribute :controls, Types::Array.of(Control).default([].freeze)
  end
end
