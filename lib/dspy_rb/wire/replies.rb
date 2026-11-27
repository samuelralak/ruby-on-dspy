# frozen_string_literal: true

module DSPyRb
  # The replies Python writes.
  module Wire
    # The model calls Python made but could not record the facts of, beside every reply's calls.
    UNRECORDED = Types::Count.default(0)

    # DSPy's defaults a call's deadline needs, read from DSPy so Ruby copies none.
    class Defaults < Shape
      attribute :num_retries, Types::Count
      attribute :lm15_timeout, Types::Number
      attribute :litellm_timeout, Types::Number
    end

    # A host's side of attach mode.
    class Host < Shape
      attribute :lms, Types::Strict::Array.of(Types::Name)
      attribute :threads, Types::Strict::Integer.constrained(gteq: 1)
      attribute :deadline, Types::Number
    end

    # Python's answer to hello.
    class Welcome < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("welcome")
      attribute :protocol, Types::Strict::Integer
      attribute :package, Types::Name
      attribute :dspy, Types::Name
      attribute :python, Types::Name
      attribute :defaults, Defaults
      attribute? :host, Host
    end

    # A described predictor's raw instructions.
    class Described < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("described")
      attribute :instruction, Types::Text
    end

    # A call that gave outputs.
    class Completed < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("completed")
      attribute :outputs, Types::Values
      attribute :calls, Types::Strict::Array.of(Call)
      attribute :unrecorded, UNRECORDED
    end

    # A request that raised.
    class Failed < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("failed")
      attribute :error, Failure
      attribute :calls, Types::Strict::Array.of(Call)
      attribute :unrecorded, UNRECORDED
    end

    # A host's stop: its class and public attributes.
    class Stop < Shape
      attribute :python_class, Types::Name
      attribute :attributes, Types::Values
    end

    # A call a host stopped.
    class Stopped < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("stopped")
      attribute :stop, Stop
      attribute :calls, Types::Strict::Array.of(Call)
      attribute :unrecorded, UNRECORDED
    end

    # A request Python would not run.
    class Refused < Shape
      # Absent when the line could not be read as a request.
      attribute? :id, Types::Id
      attribute :kind, kind_type("refused")
      attribute :reason, Types::Text
    end

    REPLIES = [
      Welcome,
      Described,
      Completed,
      Failed,
      Stopped,
      Refused
    ].freeze
    REPLY = REPLIES.to_h { [_1.kind, _1] }.freeze

    def self.error_for(reply)
      case reply
      when Failed then DSPyError.for(reply.error, reply.calls, reply.unrecorded)
      when Stopped then DSPyRb::Stopped.new(reply.stop, reply.calls, reply.unrecorded)
      when Refused then DSPyRb::Refused.new(reply.reason)
      else Error.new("an unexpected #{reply.kind} reply")
      end
    end
  end
end
