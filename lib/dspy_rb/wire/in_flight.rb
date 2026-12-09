# frozen_string_literal: true

module DSPyRb
  module Wire
    # The LM DSPy has in force where it calls Ruby back: Ruby's description it was built from, and DSPy's changes since.
    class InForce < Shape
      attribute :lm, LM | DummyLM
      attribute :changes, Types::Values
    end

    # A Ruby tool DSPy calls while serving a request, by its name, with the arguments DSPy parsed; a teacher's says so.
    class ToolCall < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("tool")
      attribute :request, Types::Id
      attribute :tool, Types::Name
      attribute :args, Types::Values
      attribute? :typed, Types::Strict::Array.of(Typed)
      attribute? :teacher, Types::Strict::Bool
      attribute? :in_force, InForce
    end

    # A step of DSPy's trace: the predictor by the name DSPy gives it, if any, with its inputs and its outputs.
    class TraceStep < Shape
      attribute? :predictor, Types::Name
      attribute :inputs, Types::Values
      attribute :outputs, Types::Values

      # Where either holds DSPy's own types, each path from inputs or outputs.
      attribute? :typed, Types::Strict::Array.of(Typed)
    end

    # A Ruby metric DSPy calls while serving a request, with how many arguments DSPy passed, and what they were.
    class MetricCall < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("metric")
      attribute :request, Types::Id
      attribute :given, Types::Count
      attribute :example, Example

      # Each left out for DSPy's None: SIMBA passes no prediction for a program that raised (simba_utils.py:37-49).
      attribute? :prediction, Types::Values
      attribute? :typed, Types::Strict::Array.of(Typed)
      attribute? :trace, Types::Strict::Array.of(TraceStep)

      # GEPA's feedback call's: the predictor it asks about, and its step of the trace (gepa.py:604-619).
      attribute? :pred_name, Types::Name
      attribute? :pred_trace, Types::Strict::Array.of(TraceStep)
      attribute? :in_force, InForce
    end

    # A Ruby program DSPy calls while serving a request, with one example's inputs; a compile's teacher says so.
    class ProgramCall < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("program")
      attribute :request, Types::Id
      attribute :inputs, Types::Values
      attribute? :typed, Types::Strict::Array.of(Typed)
      attribute? :teacher, Types::Strict::Bool
      attribute? :in_force, InForce
    end

    # DSPy's DummyLM asking for the answer its next call gives, which Ruby names by its index in the list.
    class NextCall < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("next")
      attribute :request, Types::Id
    end

    # A model call a gated request is about to send, for Ruby's gates to let go or refuse.
    class GateCall < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("gate")
      attribute :request, Types::Id
      attribute :pending, PendingCall
      attribute? :in_force, InForce
    end

    # One model call of a request, written as DSPy ends it; it may follow the request's reply.
    class Progress < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("progress")

      # Absent for a call Python could not record once its request had replied: Ruby counts it unrecorded.
      attribute? :call, Call
    end

    # DSPy's StreamResponse: a piece of a field's text as the model writes it.
    class StreamResponse < Shape
      named_in "DSPyRb"

      # Absent where a listener's predict was given with no predict_name, as DSPy gives None.
      attribute? :predict_name, Types::Name
      attribute :signature_field_name, Types::Name
      attribute :chunk, Types::Text
      attribute :is_last_chunk, Types::Strict::Bool

      def last_chunk?
        is_last_chunk
      end
    end

    # DSPy's StatusMessage, such as a tool's start and end.
    class StatusMessage < Shape
      named_in "DSPyRb"

      attribute :message, Types::Text
    end

    # A value DSPy streamed for a request, written before its reply.
    class Streamed < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("streamed")
      attribute :value, StreamResponse | StatusMessage
    end

    # Python is alive, written while a request or a model call of Ruby's is open in it, whatever DSPy waits on.
    class Alive < Shape
      attribute :kind, kind_type("alive")
    end

    # A Ruby exception, for Python to raise in the thread waiting on its callback.
    class RubyFailure < Shape
      attribute :ruby_class, Types::Name
      attribute :message, Types::Text
      attribute :fatal, Types::Strict::Bool

      # The nested request whose own Python exception this one carries back.
      attribute? :of, Types::Id
    end

    # One input of a call made within a callback: the call's request, and the input's name.
    class CallInput < Shape
      attribute :request, Types::Id
      attribute :name, Types::Name
    end

    # An Array or Hash given to calls and changed after, as it ended, as DSPy's trace holds it (predict.py:251).
    class Ended < Shape
      attribute :inputs, Types::Strict::Array.of(CallInput)
      attribute :value, Types::JsonValue
      attribute? :typed, Types::Strict::Array.of(Typed)
    end

    # What a callback's Ruby code returned: a value, or a prediction's outputs.
    class Returned < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("returned")
      attribute? :value, Types::JsonValue
      attribute? :prediction, Types::Values
      attribute? :typed, Types::Strict::Array.of(Typed)
      attribute? :ended, Types::Strict::Array.of(Ended)
    end

    # A callback whose Ruby code raised.
    class Raised < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("raised")
      attribute :error, RubyFailure
      attribute? :ended, Types::Strict::Array.of(Ended)
    end

    # Ruby stopped waiting on a request, which takes no reply: nothing more starts for it.
    class Cancel < Shape
      attribute :kind, kind_type("cancel")
      attribute :of, Types::Id
    end

    CALLBACKS = [
      ToolCall,
      MetricCall,
      ProgramCall,
      NextCall,
      GateCall
    ].freeze
  end
end
