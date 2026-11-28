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

    # A Ruby tool to read back DSPy's own schema of its arguments and its text for.
    class DescribeTool < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("describe_tool")
      attribute :tool, Tool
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

    # DSPy's Evaluate options beside devset and metric (dspy/evaluate/evaluate.py:71-85); left out, DSPy's defaults.
    class EvaluateOptions < Shape
      attribute? :num_threads, Types::Strict::Integer
      attribute? :display_progress, Types::Strict::Bool
      attribute? :display_table, Types::Strict::Bool | Types::Strict::Integer
      attribute? :max_errors, Types::Strict::Integer
      attribute? :provide_traceback, Types::Strict::Bool
      attribute? :failure_score, Types::Number
      attribute? :save_as_csv, Types::Path
      attribute? :save_as_json, Types::Path
    end

    # What one call of DSPy's Evaluate overrides beside program, metric and devset (dspy/evaluate/evaluate.py:117-128).
    class EvaluateOverrides < Shape
      attribute? :num_threads, Types::Strict::Integer
      attribute? :display_progress, Types::Strict::Bool
      attribute? :display_table, Types::Strict::Bool | Types::Strict::Integer
      attribute? :callback_metadata, Types::Values
      attribute? :save_as_csv, Types::Path
      attribute? :save_as_json, Types::Path
    end

    # DSPy's Evaluate of a program over a devset, scored by a metric; DSPy applies its call's overrides.
    class Evaluate < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("evaluate")
      attribute :program, Predictor | RubyProgram
      attribute :devset, Types::Strict::Array.of(Example)
      attribute :metric, Metric | RubyMetric
      attribute? :component, Types::Name

      # Left out when none is configured: DSPy then runs it on a host's configured LM, else with none, failing each
      # row that calls a model.
      attribute? :lm, LM | HostLM
      attribute? :adapter, Adapter
      attribute :options, EvaluateOptions
      attribute :overrides, EvaluateOverrides
      attribute? :within, Types::Id
    end

    # One call of one of DSPy's metrics, on an example and a prediction's outputs.
    class Measure < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("measure")
      attribute :metric, Metric
      attribute :example, Example
      attribute :prediction, Types::Values

      # Left out when none is configured: DSPy then runs it on a host's configured LM, else with none, as for a
      # metric that calls no model.
      attribute? :lm, LM | HostLM
      attribute? :adapter, Adapter
      attribute? :within, Types::Id
    end

    REQUESTS = [
      Hello,
      Describe,
      DescribeTool,
      CallRequest,
      Evaluate,
      Measure
    ].freeze

    # Served on Python's pool, so Ruby admits at most `threads` of them that serve no callback.
    POOLED = [
      CallRequest,
      Evaluate,
      Measure
    ].freeze
  end
end
