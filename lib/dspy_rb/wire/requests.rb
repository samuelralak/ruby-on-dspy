# frozen_string_literal: true

module DSPyRb
  module Wire
    # Ruby's first request.
    class Hello < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("hello")
      attribute :protocol, Types::Strict::Integer
    end

    # A predictor to read back the raw instructions of.
    class Describe < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("describe")
      attribute :predictor, Predictor

      # The callback being served when Ruby asked: Python serves it on the thread that waits for that callback.
      attribute? :within, Types::Id
    end

    # One predictor call.
    class CallRequest < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("call")
      attribute :predictor, Predictor
      attribute? :component, Types::Name
      attribute :lm, LM | HostLM
      attribute? :adapter, Adapter
      attribute :inputs, Types::Values
      attribute? :within, Types::Id
    end

    REQUESTS = [
      Hello,
      Describe,
      CallRequest
    ].freeze

    # Served on Python's pool, so Ruby admits at most `threads` of them that serve no callback.
    POOLED = [CallRequest].freeze
  end
end
