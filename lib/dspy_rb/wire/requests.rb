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
    end

    REQUESTS = [
      Hello,
      Describe,
      CallRequest
    ].freeze
  end
end
