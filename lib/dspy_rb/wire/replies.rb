# frozen_string_literal: true

module DSPyRb
  # The replies Python writes.
  module Wire
    # The model calls Python made but could not record the facts of: they never arrive.
    UNRECORDED = Types::Count.default(0)

    # The model calls still running as the reply was written: each one's progress follows it.
    RUNNING = Types::Count.default(0)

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

    # DSPy's own view of a Ruby tool: its arguments' JSON schema (Tool.args) and its text (str(tool)).
    class ToolDescribed < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("tool_described")
      attribute :args, Types::Values
      attribute :text, Types::Text
    end

    # A call that gave outputs.
    class Completed < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("completed")
      attribute :outputs, Types::Values
      attribute :unrecorded, UNRECORDED
      attribute :running, RUNNING
    end

    # An evaluate's score, DSPy's percentage, and its results in devset order.
    class Evaluated < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("evaluated")
      attribute :score, Types::Number
      attribute :results, Types::Strict::Array.of(Result)
      attribute :unrecorded, UNRECORDED
      attribute :running, RUNNING
    end

    # A metric's score, from one call.
    class Measured < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("measured")
      attribute :score, Score
      attribute :unrecorded, UNRECORDED
      attribute :running, RUNNING
    end

    # What a direct call gave: DSPy's list of outputs, a candidate's each, as text or as an object where DSPy gives one.
    class Generated < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("generated")
      attribute :outputs, Types::Strict::Array.of(Types::JsonValue)
      attribute :unrecorded, UNRECORDED
      attribute :running, RUNNING
    end

    # One split of a loaded dataset: its Examples, or the error DSPy raised as it was read.
    class Split < Shape
      attribute :name, Types::Name
      attribute? :examples, Types::Strict::Array.of(Example)
      attribute? :error, Failure
    end

    # What a load gave: a dataset's splits, or the one list of Examples DSPy gave.
    class Loaded < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("loaded")
      attribute? :splits, Types::Strict::Array.of(Split)
      attribute? :examples, Types::Strict::Array.of(Example)
      attribute :unrecorded, UNRECORDED
      attribute :running, RUNNING
    end

    # The rows' indices in Python's order: one list, or a split's train and test.
    class Permuted < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("permuted")
      attribute :parts, Types::Strict::Array.of(Types::Strict::Array.of(Types::Count))
    end

    # A request that raised.
    class Failed < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("failed")
      attribute :error, Failure
      attribute :unrecorded, UNRECORDED
      attribute :running, RUNNING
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
      attribute :unrecorded, UNRECORDED
      attribute :running, RUNNING
    end

    # A request cancelled, by Ruby or because the request whose callback it serves was: nothing more starts for it.
    class Cancelled < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("cancelled")
      attribute :unrecorded, UNRECORDED
      attribute :running, RUNNING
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
      ToolDescribed,
      Completed,
      Evaluated,
      Measured,
      Generated,
      Loaded,
      Permuted,
      Failed,
      Stopped,
      Cancelled,
      Refused
    ].freeze
  end
end
