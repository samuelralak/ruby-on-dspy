# frozen_string_literal: true

module DSPyRb
  module Wire
    # A record's field, as pydantic's create_model takes it: its annotation, and its description and default if given.
    class RecordField < Shape
      attribute :name, Types::Identifier
      attribute :type, Types::Name
      attribute? :desc, Types::Text
      attribute :required, Types::Strict::Bool
      attribute? :default, Types::JsonValue
    end

    # A type made from data: DSPy's Noul[...], Score[...], Choice[...] or Literal[...], or a record's pydantic model.
    class CustomType < Shape
      attribute :kind, Types::Strict::String.enum("Noul", "Score", "Choice", "Literal", "Record")
      attribute? :options, Types::Strict::Array.of(Types::JsonValue)
      attribute? :ruby, Types::Constant
      attribute? :fields, Types::Strict::Array.of(RecordField)
    end

    # A signature's field, with its type and description only when given.
    class Field < Shape
      attribute :name, Types::Identifier
      attribute :role, Types::Strict::String.enum("input", "output")
      attribute? :type, Types::Name
      attribute? :desc, Types::Text

      # Each declared type its annotation names, by that name, for DSPy's make_signature(custom_types=).
      attribute? :custom_types, Types::Strict::Hash.map(Types::Placeholder, CustomType)
    end

    # One argument of a Ruby tool, with its type and description only when given.
    class ToolArg < Shape
      attribute :name, Types::Identifier
      attribute? :type, Types::Name
      attribute? :desc, Types::Text
      attribute :required, Types::Strict::Bool

      # Left out for nil, which an argument that is not required defaults to when it declares none.
      attribute? :default, Types::JsonValue

      # Each declared type its annotation names, as a field's.
      attribute? :custom_types, Types::Strict::Hash.map(Types::Placeholder, CustomType)
    end

    # A Ruby tool, for Python's stand-in that DSPy reads as it reads a function.
    class Tool < Shape
      attribute :name, Types::Name
      attribute? :desc, Types::Text
      attribute :args, Types::Strict::Array.of(ToolArg)
    end

    # One of DSPy's own metrics by its name and DSPy's options for it: DSPyRb::Metric's description.
    class Metric < Shape
      attribute :name,
                Types::Strict::String.enum(
                  "answer_exact_match",
                  "answer_passage_match",
                  "semantic_f1",
                  "complete_and_grounded",
                  "gsm8k_metric",
                  "math_metric"
                )
      attribute? :frac, Types::Number
      attribute? :threshold, Types::Number
      attribute? :decompositional, Types::Strict::Bool
    end

    # One of DSPy's own datasets (dspy/datasets/) by its class's name in snake case, with the options its class takes.
    class DSPyDataset < Shape
      attribute :name, Types::Strict::String.enum("hot_pot_qa", "gsm8k", "math", "colors")
      attribute? :train_seed, Types::Strict::Integer
      attribute? :train_size, Types::Strict::Integer
      attribute? :eval_seed, Types::Strict::Integer
      attribute? :dev_size, Types::Strict::Integer
      attribute? :test_size, Types::Strict::Integer
      attribute? :input_keys, Types::Strict::Array.of(Types::Name)
      attribute? :only_hard_examples, Types::Strict::Bool
      attribute? :keep_details, Types::Strict::Bool | Types::Text
      attribute? :unofficial_dev, Types::Strict::Bool
      attribute? :sort_by_suffix, Types::Strict::Bool
      attribute? :subset, Types::Name
    end

    # A dataset DSPy's DataLoader loads through Hugging Face's load_dataset (dspy/datasets/dataloader.py:16-61).
    class HubDataset < Shape
      attribute :dataset_name, Types::Name
      attribute :arguments, Types::Strict::Array.of(Types::JsonValue)
      attribute :options, Types::Values
      attribute? :fields, Types::Strict::Array.of(Types::Name)
      attribute? :input_keys, Types::Strict::Array.of(Types::Name)
    end

    # A file DSPy's DataLoader reads (dspy/datasets/dataloader.py:63-121), with the fields and input keys it keeps.
    class DataFile < Shape
      attribute :format, Types::Strict::String.enum("csv", "json", "parquet")
      attribute :file_path, Types::Path
      attribute? :fields, Types::Strict::Array.of(Types::Name)
      attribute? :input_keys, Types::Strict::Array.of(Types::Name)
    end

    # One parameter of a Ruby metric, as Ruby reports it, so Python's stand-in takes what the metric takes.
    class Parameter < Shape
      attribute? :name, Types::Name
      attribute :kind, Types::Strict::String.enum("req", "opt", "rest", "keyreq", "key", "keyrest")
    end

    # A Ruby metric, by the name DSPy shows for it, and its parameters.
    class RubyMetric < Shape
      attribute :ruby, Types::Name
      attribute :parameters, Types::Strict::Array.of(Parameter)
    end

    # A model, DSPy's open option set, and the variable naming its key: DSPyRb::LM's description.
    class LM < Shape
      # No key travels in a request: Python reads it from its own environment.
      REFUSED = "api_key: is refused: set the key in DSPyRb.config.env, under the provider's own variable or the " \
                "one api_key_env: names"

      # DSPy would send it to the provider as an option of the call.
      NAMED = "api_key_env: is refused here: name the key's variable as the LM is made, in " \
              "DSPyRb::LM[model, api_key_env:]"

      # Its model, option set and DSPy's connection settings, which a copy would take (base_lm.py:351-366, lm.py:49-57).
      KEPT = %i[
        model
        kwargs
        api_base
        base_url
        custom_llm_provider
        api_version
        organization
        project
        headers
        extra_headers
        extra_query
        azure_ad_token_provider
      ].freeze

      # Refused here, never repeating the key; the constraint carries api_key's rule into wire.json for Python.
      Options = Types::Values.constructor { |options| options.key?(:api_key) ? raise(Error, REFUSED) : options }
                             .constructor { |options| options.key?(:api_key_env) ? raise(Error, NAMED) : options }
                             .constrained(excludes: :api_key)

      # One copy's options, refused as an LM's are, and any that would change where its calls go or their key.
      Copy = Types::Values.constructor { |options| Options[kept(options, "a copy")] }.constrained(excludes: :api_key)

      # A predictor's options for its calls, DSPy's config, refused as a copy's are, since DSPy sends them with each.
      Config = Types::Values.constructor { |options| Options[kept(options, "config")] }.constrained(excludes: :api_key)

      attribute :model, Types::Name
      attribute :options, Options
      attribute? :api_key_env, Types::Name

      # The copies made from it in order, each made in Python by DSPy's own lm.copy(**options).
      attribute? :copies, Types::Strict::Array.of(Copy)

      # `options` as given; one of KEPT is refused by its name, never its value.
      def self.kept(options, place)
        moved = KEPT.find { options.key?(_1) }

        return options unless moved

        remedy = "for another model, host or provider, make a new DSPyRb::LM"

        raise Error, "#{moved}: is refused in #{place}, which keeps its LM's model, host and key: #{remedy}"
      end

      private_class_method :kept
    end

    # DSPy's chat, JSON or XML adapter with its options.
    class Adapter < Shape
      named_in "DSPyRb"

      attribute :kind, Types::Strict::String.enum("chat", "json", "xml")
      attribute :options, Types::Values

      def self.chat(**options)
        new(kind: "chat", options:)
      end

      def self.json(**options)
        new(kind: "json", options:)
      end

      def self.xml(**options)
        new(kind: "xml", options:)
      end
    end

    # DSPy's own test model's answers and options (dspy/utils/dummies.py:16): DSPyRb::DummyLM's description.
    class DummyLM < Shape
      # Each text a String, though Ruby's reader gives a Symbol for a key Python writes back.
      Text = Types::Text.constructor(->(text) { text.is_a?(::Symbol) ? text.to_s : text })

      attribute :answers, Types::Strict::Array.of(Types::Values) | Types::Strict::Hash.map(Text, Types::Values)
      attribute? :follow_examples, Types::Strict::Bool
      attribute? :reasoning, Types::Strict::Bool
      attribute? :adapter, Adapter
      attribute? :copies, Types::Strict::Array.of(LM::Copy)
    end

    # A predictor as DSPy builds it.
    class Predictor < Shape
      attribute :kind, Types::Strict::String.enum("predict", "chain_of_thought", "react")
      attribute :fields, Types::Strict::Array.of(Field)
      attribute? :reasoning, Types::Strict::String.enum("written")
      attribute? :instructions, Types::Text
      attribute? :demos, Types::Strict::Array.of(Example)

      # DSPy's per-output decision settings, its Predict's own `fields`, which DSPy checks as each call starts.
      attribute? :decisions, Types::Values

      # Its own LM and options, which its calls go by ahead of the LM in force (dspy/predict/predict.py:156-159).
      attribute? :lm, LM | DummyLM
      attribute? :config, LM::Config

      # A ReAct's tools, its turn budget, and the signature's own instructions, which ReAct writes into its text.
      attribute? :tools, Types::Strict::Array.of(Tool)
      attribute? :max_iters, Types::Count
      attribute? :task, Types::Text

      # Marked by an optimizer, as DSPy marks the program it gives: a compiled module's predictors stay as they are.
      attribute? :compiled, Types::Strict::Bool

      # A compile's teacher, whose tools' callbacks say so, for Ruby to call the teacher's tools.
      attribute? :teacher, Types::Strict::Bool
    end

    # A predictor of a Ruby program at the path of instance variables it is held at, else the earlier path holding it.
    class Part < Shape
      attribute :path, Types::Name
      attribute? :predictor, Predictor
      attribute? :same, Types::Name

      # The earlier path whose predictor holds the same model object, which DSPy's get_lm counts once by identity.
      attribute? :lm_from, Types::Name
    end

    # A Ruby program DSPy calls back, by its class's name; for a compile, its parts and the compiled marks it holds.
    class RubyProgram < Shape
      attribute :ruby, Types::Name
      attribute? :parts, Types::Strict::Array.of(Part)

      # Its own mark, as a predictor's is, apart from the paths of its compiled modules, which any variable may name.
      attribute? :compiled, Types::Strict::Bool
      attribute? :compiled_modules, Types::Strict::Array.of(Types::Name)

      # A compile's teacher, whose program callbacks say so, for Ruby to call the teacher's forward.
      attribute? :teacher, Types::Strict::Bool

      # Its Ruby source, which MIPROv2's program-aware proposer reads as it reads a Python program's.
      attribute? :source, Types::Strict::String
    end

    # A predictor's state by its name: its raw instructions and decision settings when they changed, and its demos.
    class PredictorState < Shape
      attribute :name, Types::Name
      attribute? :instructions, Types::Text
      attribute :demos, Types::Strict::Array.of(Example)

      # Each output's settings that changed, one DSPy dropped as nil, as Predict#with_fields takes them.
      attribute? :decisions, Types::Values

      # The LM it holds, as Ruby described it where DSPy's state of it is unchanged; left out for none.
      attribute? :lm, LM | DummyLM
    end

    # What a compile or a load gave: each predictor DSPy's optimizers see, and whether DSPy marked it compiled.
    class ProgramState < Shape
      attribute :predictors, Types::Strict::Array.of(PredictorState)
      attribute :compiled, Types::Strict::Bool
    end
  end
end
