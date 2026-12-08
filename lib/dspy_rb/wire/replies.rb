# frozen_string_literal: true

module DSPyRb
  # The replies Python writes.
  module Wire
    # The model calls Python made but could not record the facts of: they never arrive.
    UNRECORDED = Types::Count.default(0)

    # The model calls still running as the reply was written: each one's progress follows it.
    RUNNING = Types::Count.default(0)

    # Python's answer to hello.
    class Welcome < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("welcome")
      attribute :protocol, Types::Strict::Integer
      attribute :package, Types::Name
      attribute :dspy, Types::Name
      attribute :python, Types::Name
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

    # DSPy's own lm.kwargs of a described LM.
    class LMDescribed < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("lm_described")
      attribute :kwargs, Types::Values
    end

    # A call that gave outputs.
    class Completed < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("completed")
      attribute :outputs, Types::Values
      attribute? :typed, Types::Strict::Array.of(Typed)

      # Each candidate's outputs where it asked for several, in DSPy's order, as the Example DSPy's Prediction is.
      attribute? :completions, Types::Strict::Array.of(Example)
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
      attribute :score, MetricScore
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

    # What a compile gave, read back for Ruby to apply to a copy of the student.
    class Compiled < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("compiled")
      attribute :state, ProgramState

      # GEPA's detailed results where track_stats asks, DSPy's to_dict as JSON values (gepa/gepa.py:142-168).
      attribute? :results, Types::Values

      # Where the results hold DSPy's own types, as best_outputs_valset's Predictions.
      attribute? :typed, Types::Strict::Array.of(Typed)

      # ReAnchor's report, which DSPy keeps on the optimizer (dspy/teleprompt/reanchor/reanchor.py:74-78).
      attribute? :report, Types::Values
      attribute :unrecorded, UNRECORDED
      attribute :running, RUNNING
    end

    # A program's state written.
    class StateSaved < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("state_saved")
      attribute? :state, Types::JsonValue
    end

    # A program's state loaded, read back for Ruby to apply.
    class StateLoaded < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("state_loaded")
      attribute :state, ProgramState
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

    # A made value's fields, as DSPy dumps them to be validated back.
    class Made < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("made")
      attribute :fields, Types::Values
    end

    # A request that raised.
    class Failed < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("failed")
      attribute :error, Failure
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

    # A compile or a load that gave state a Ruby program cannot hold: what did not fit.
    class Unfit < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("unfit")
      attribute :reason, Types::Text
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
      LMDescribed,
      Completed,
      Evaluated,
      Measured,
      Generated,
      Compiled,
      StateSaved,
      StateLoaded,
      Loaded,
      Permuted,
      Made,
      Failed,
      Cancelled,
      Unfit,
      Refused
    ].freeze

    # The replies that carry their request's counts.
    COUNTED = REPLIES.select { _1.attribute_names.include?(:running) }.freeze
  end
end
