# frozen_string_literal: true

module DSPyRb
  module Wire
    # A Ruby tool DSPy calls while serving a request, by its name, with the arguments DSPy parsed.
    class ToolCall < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("tool")
      attribute :request, Types::Id
      attribute :tool, Types::Name
      attribute :args, Types::Values
    end

    # One model call of a request, written as DSPy ends it; it may follow the request's reply.
    class Progress < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("progress")
      attribute :call, Call
    end

    # A Ruby exception, for Python to raise in the thread waiting on its callback.
    class RubyFailure < Shape
      attribute :ruby_class, Types::Name
      attribute :message, Types::Text
      attribute :fatal, Types::Strict::Bool

      # The nested request whose own Python exception this one carries back.
      attribute? :of, Types::Id
    end

    # What a callback's Ruby code returned: a value, or a prediction's outputs.
    class Returned < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("returned")
      attribute? :value, Types::Value
      attribute? :prediction, Types::Values
    end

    # A callback whose Ruby code raised.
    class Raised < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("raised")
      attribute :error, RubyFailure
    end

    # Ruby stopped waiting on a request, which takes no reply: nothing more starts for it.
    class Cancel < Shape
      attribute :kind, kind_type("cancel")
      attribute :of, Types::Id
    end

    CALLBACKS = [ToolCall].freeze
  end
end
