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

    # An LM or a DummyLM to read back DSPy's own lm.kwargs of.
    class DescribeLM < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("describe_lm")
      attribute :lm, LM | DummyLM
    end

    # DSPy's StreamListener of an output: DSPyRb::StreamListener["answer", allow_reuse: true].
    class StreamListener < Shape
      attribute :signature_field_name, Types::Name
      attribute? :predict_path, Types::Name
      attribute? :predict_name, Types::Name
      attribute? :allow_reuse, Types::Strict::Bool
    end

    # One call of a predictor, or of a Ruby program streamed whole.
    class CallRequest < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("call")
      attribute :program, Predictor | RubyProgram
      attribute? :component, Types::Name

      # Left out in a callback with none set in it: the call runs under DSPy's settings there, as a Python program's.
      attribute? :lm, LM | DummyLM
      attribute? :adapter, Adapter
      attribute :inputs, Types::Values
      attribute? :typed, Types::Strict::Array.of(Typed)
      attribute? :within, Types::Id
      attribute? :gated, Types::Strict::Bool

      # DSPy's lm= and config= for this call alone, ahead of the predictor's own (dspy/predict/predict.py:156-159).
      attribute? :call_lm, LM | DummyLM
      attribute? :call_config, LM::Config

      # Present for a streamed call: Python runs it under DSPy's streamify, each value a Streamed line before the reply.
      attribute? :listeners, Types::Strict::Array.of(StreamListener)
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

      # Left out when none is configured: DSPy then runs on its own LM, if any, else each row calling a model fails.
      attribute? :lm, LM | DummyLM
      attribute? :adapter, Adapter
      attribute :options, EvaluateOptions
      attribute :overrides, EvaluateOverrides
      attribute? :within, Types::Id
      attribute? :gated, Types::Strict::Bool
    end

    # One call of one of DSPy's metrics, on an example and a prediction's outputs.
    class Measure < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("measure")
      attribute :metric, Metric
      attribute :example, Example
      attribute :prediction, Types::Values
      attribute? :typed, Types::Strict::Array.of(Typed)

      # Left out when none is configured: DSPy then runs on its own LM, if any, as for a metric that calls no model.
      attribute? :lm, LM | DummyLM
      attribute? :adapter, Adapter
      attribute? :within, Types::Id
      attribute? :gated, Types::Strict::Bool
    end

    # A direct call of an LM, as DSPy's lm(prompt, **options): no predictor, its options passed whole.
    class Generate < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("generate")
      attribute :lm, LM | DummyLM

      # The adapter in force, as DSPy's call runs under it: only a DummyLM reads it, to format its answer.
      attribute? :adapter, Adapter
      attribute :prompt, Types::Text

      # As an LM's own, cache and rollout_id among them, no key ever.
      attribute :options, LM::Options
      attribute? :within, Types::Id
      attribute? :gated, Types::Strict::Bool
    end

    # One of DSPy's optimizers compiling a student, a predictor or a Ruby program, on a trainset.
    class Compile < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("compile")
      attribute :optimizer, OPTIMIZER_OPTIONS.reduce(:|)
      attribute? :compiling, COMPILE_OPTIONS.reduce(:|)
      attribute :student, Predictor | RubyProgram
      attribute :trainset, Types::Strict::Array.of(Example)

      # Left out when none is configured: an optimizer that calls no model needs none.
      attribute? :lm, LM | DummyLM
      attribute? :adapter, Adapter
      attribute? :within, Types::Id
      attribute? :gated, Types::Strict::Bool
    end

    # DSPy's own save of a program's state to a JSON file, which Python writes.
    class SaveState < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("save_state")
      attribute :program, Predictor | RubyProgram

      # Absent asks for DSPy's dump_state, the state save writes less its versions.
      attribute? :path, Types::Path
      attribute? :within, Types::Id
    end

    # DSPy's own load of a program's state from a JSON file, read back as a compile's is.
    class LoadState < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("load_state")
      attribute :program, Predictor | RubyProgram

      # A file's path, for DSPy's load, or a state dump_state gave, for its load_state.
      attribute :source, Types::Path | Types::Values
      attribute? :within, Types::Id
    end

    # Rows DSPy's own code loads: one of its datasets, a Hugging Face dataset, or a file.
    class Load < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("load")
      attribute :source, DSPyDataset | HubDataset | DataFile
      attribute? :within, Types::Id
    end

    # Python's order of a count of rows' indices, by random.Random(seed) or DSPy's DataLoader (dataloader.py:123-200).
    class Permute < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("permute")
      attribute :draw, Types::Strict::String.enum("shuffle", "sample", "train_test_split")
      attribute :count, Types::Count
      attribute? :seed, Types::Strict::Integer

      # Any Integer, since Python refuses a count the rows cannot give, a negative one too, with its own error.
      attribute? :k, Types::Strict::Integer
      attribute? :train_size, Types::Number
      attribute? :test_size, Types::Number
      attribute? :random_state, Types::Strict::Integer
    end

    # Audio samples as numpy's dtype, in frames of channels (dspy/adapters/types/audio.py:139).
    class Samples < Shape
      # soundfile's dtypes (soundfile.py:1405-1410), each packed by Ruby in the order numpy reads on this machine.
      PACKS = { "float64" => "d*", "float32" => "f*", "int32" => "l*", "int16" => "s*" }.freeze

      attribute :dtype, Types::Strict::String.enum(*PACKS.keys)
      attribute :channels, Types::Strict::Integer.constrained(gteq: 1)
    end

    # One of DSPy's media constructors, run in Python as DSPy's own call: its argument in one form, and its keywords.
    class Make < Shape
      attribute :id, Types::Id
      attribute :kind, kind_type("make")
      attribute :type, Types::Strict::String.enum("Image", "Audio", "File")
      attribute :constructor,
                Types::Strict::String.enum("new", "from_path", "from_url", "from_array", "from_bytes", "from_file_id")
      attribute? :text, Types::Text
      attribute? :path, Types::Path

      # Bytes as base64, as DSPy's own sandbox sends them (dspy/primitives/sandbox_guest.py:110-123); samples' too.
      attribute? :bytes, Types::Text
      attribute? :samples, Samples
      attribute :options, Types::Values
      attribute? :within, Types::Id
    end

    REQUESTS = [
      Hello,
      Describe,
      DescribeTool,
      DescribeLM,
      CallRequest,
      Evaluate,
      Measure,
      Generate,
      Compile,
      SaveState,
      LoadState,
      Load,
      Permute,
      Make
    ].freeze

    # The requests whose DSPy code may call a model; a gated one asks Ruby's gates before each call it makes.
    CALLED = [
      CallRequest,
      Evaluate,
      Measure,
      Generate,
      Compile
    ].freeze

    # Served on Python's pool, so Ruby admits at most `threads` of them that serve no callback.
    POOLED = [
      CallRequest,
      Evaluate,
      Measure,
      Generate,
      Compile,
      SaveState,
      LoadState,
      Load,
      Make
    ].freeze
  end
end
