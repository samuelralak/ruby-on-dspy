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

  # A mistake the harness must catch: the case with one thing changed, and the first way its run must differ.
  class Control < Dry::Struct
    schema schema.strict

    attribute :name, Types::String
    attribute :differs, Types::String.default("sent other bodies")
    attribute? :reference, Types::String

    # nil drops the case's adapter, leaving DSPy's implicit one.
    attribute? :adapter, Types.Instance(DSPyRb::Wire::Adapter).optional
    attribute? :options, Types::Hash
    attribute? :api_key_env, Types::String.optional
    attribute? :answers, Types::Array | Types::Hash
    attribute? :runs, Types::Array.of(Run)

    # The start of each warning DSPy logs running its reference, which it checks; none is logged otherwise.
    attribute :warns, Types::Array.of(Types::String).default([].freeze)
  end

  # A Ruby program, the name of its reference in python/tests/support/parity/reference.py, and how to run both.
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

    # A DummyLM's answers in place of the stand-in's model, `options` its own: it sends no request, so outcomes compare.
    attribute? :answers, Types::Array | Types::Hash

    # None leaves DSPy's implicit adapter.
    attribute? :adapter, Types.Instance(DSPyRb::Wire::Adapter)
    attribute :controls, Types::Array.of(Control).default([].freeze)

    # Its calls are made at once, as an evaluate's workers make them, so they arrive in any order.
    attribute :at_once, Types::Bool.default(false)

    # The start of each warning DSPy logs running its reference, in order; none is logged otherwise.
    attribute :warns, Types::Array.of(Types::String).default([].freeze)

    # The components of a metric's judges, whose calls hold texts of their own; nil for a Ruby metric's predictor.
    attribute :judges, Types::Array.of(Types::String.optional).default([].freeze)

    # Its calls of no component are direct LM calls, which hold no instruction, since no predictor makes them.
    attribute :direct, Types::Bool.default(false)

    # Its bodies and outcomes show a tool's traceback, compared by its frames' functions and its last line alone.
    attribute :tracebacks, Types::Bool.default(false)

    # The Ruby source the reference's program is read as, where MIPROv2's program-aware proposer reads one.
    attribute? :source, Types::String

    # Run in Ruby under a gate that lets each call go, so its requests prove a gate changes none of them.
    attribute :gated, Types::Bool.default(false)

    # It loads data with DSPy's DataLoader, the first use of which imports pandas and Hugging Face's datasets.
    attribute :loads_data, Types::Bool.default(false)

    # How long each of its runs is waited for.
    def wait
      loads_data ? Support::LOADING : Support::WAIT
    end

    def seen(value)
      tracebacks ? Traceback.shown(value) : value
    end

    # Its body as seen, its length that body's own, since a path's length is the machine's.
    def seen_request(request)
      return request unless tracebacks

      body = JSON.generate(seen(JSON.parse(request["body"])))

      request.merge("body" => body, "headers" => request["headers"].merge("content-length" => body.bytesize.to_s))
    end
  end
end
