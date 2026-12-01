# frozen_string_literal: true

module DSPyRb
  module Wire
    # DSPy's LabeledFewShot options (dspy/teleprompt/vanilla.py:7-8), by its name; left out, the default meta records.
    class LabeledFewShotOptions < Shape
      attribute :name, kind_type("labeled_few_shot")

      # Any Integer, as DSPy takes it: one it cannot sample raises, and a slice takes a negative one (vanilla.py:20-23).
      attribute? :k, Types::Strict::Integer.meta(dspy_default: 16)
    end

    # What LabeledFewShot's compile takes beside the student and trainset (dspy/teleprompt/vanilla.py:10), by its name.
    class LabeledFewShotCompile < Shape
      attribute :name, kind_type("labeled_few_shot")
      attribute? :sample, Types::Strict::Bool.meta(dspy_default: true)
    end

    # The settings DSPy puts in force for a teacher's runs (dspy/teleprompt/bootstrap.py:191): its LM, as the docs pass.
    class TeacherSettings < Shape
      attribute? :lm, LM | DummyLM
    end

    # DSPy's BootstrapFewShot options (dspy/teleprompt/bootstrap.py:37-46), by its name; left out, DSPy's default.
    class BootstrapFewShotOptions < Shape
      attribute :name, kind_type("bootstrap_few_shot")
      attribute? :metric, Metric | RubyMetric

      # A number the metric's value is compared with by >=, as DSPy compares it (bootstrap.py:210-211).
      attribute? :metric_threshold, Types::Number
      attribute? :teacher_settings, TeacherSettings
      attribute? :max_bootstrapped_demos, Types::Strict::Integer.meta(dspy_default: 4)
      attribute? :max_labeled_demos, Types::Strict::Integer.meta(dspy_default: 16)
      attribute? :max_rounds, Types::Strict::Integer.meta(dspy_default: 1)

      # Left out, DSPy's own setting (bootstrap.py:221).
      attribute? :max_errors, Types::Strict::Integer
    end

    # What BootstrapFewShot's compile takes beside the student and trainset (dspy/teleprompt/bootstrap.py:87).
    class BootstrapFewShotCompile < Shape
      attribute :name, kind_type("bootstrap_few_shot")
      attribute? :teacher, Predictor | RubyProgram
    end

    # DSPy's GEPA options (dspy/teleprompt/gepa/gepa.py:396-433), by its name; left out, DSPy's default.
    class GEPAOptions < Shape
      attribute :name, kind_type("gepa")

      # One taking GEPA's five arguments, which DSPy checks (gepa.py:435-441), and giving a score or a feedback.
      attribute :metric, Metric | RubyMetric
      attribute? :auto, Types::Strict::String.enum("light", "medium", "heavy")
      attribute? :max_full_evals, Types::Strict::Integer
      attribute? :max_metric_calls, Types::Strict::Integer
      attribute? :reflection_minibatch_size, Types::Strict::Integer.meta(dspy_default: 3)

      # By gepa's names for its strategies and selectors, which gepa checks (gepa 0.1.4, api.py:307-346).
      attribute? :candidate_selection_strategy, Types::Strict::String.meta(dspy_default: "pareto")
      attribute? :reflection_lm, LM | DummyLM
      attribute? :skip_perfect_score, Types::Strict::Bool.meta(dspy_default: true)
      attribute? :add_format_failure_as_feedback, Types::Strict::Bool.meta(dspy_default: false)
      attribute? :component_selector, Types::Strict::String.meta(dspy_default: "round_robin")
      attribute? :use_merge, Types::Strict::Bool.meta(dspy_default: true)

      # Never None, though DSPy's annotation allows it: gepa compares it with < (gepa 0.1.4, core/engine.py:548).
      attribute? :max_merge_invocations, Types::Strict::Integer.meta(dspy_default: 5)
      attribute? :num_threads, Types::Strict::Integer
      attribute? :failure_score, Types::Number.meta(dspy_default: 0.0)
      attribute? :perfect_score, Types::Number.meta(dspy_default: 1.0)

      # The folder gepa writes its state to, a pickle it resumes from (gepa 0.1.4, api.py:176).
      attribute? :log_dir, Types::Path
      attribute? :track_stats, Types::Strict::Bool.meta(dspy_default: false)
      attribute? :track_best_outputs, Types::Strict::Bool.meta(dspy_default: false)
      attribute? :warn_on_score_mismatch, Types::Strict::Bool.meta(dspy_default: true)
      attribute? :seed, Types::Strict::Integer.meta(dspy_default: 0)
      attribute? :gepa_kwargs, Types::Values

      # nil gives None, an unseeded run, where leaving it out gives DSPy's 0 (gepa.py:430, 602).
      attribute? :none, Types::Strict::Array.of(Types::Strict::String.enum("seed"))
    end

    # What GEPA's compile takes beside the student and trainset (dspy/teleprompt/gepa/gepa.py:542-549).
    class GEPACompile < Shape
      attribute :name, kind_type("gepa")

      # Taken as DSPy's signature takes it, and refused by DSPy itself (gepa.py:562).
      attribute? :teacher, Predictor | RubyProgram
      attribute? :valset, Types::Strict::Array.of(Example)
    end

    # Every optimizer's options and its compile's, which a compile request takes.
    OPTIMIZER_OPTIONS = [LabeledFewShotOptions, BootstrapFewShotOptions, GEPAOptions].freeze
    COMPILE_OPTIONS = [LabeledFewShotCompile, BootstrapFewShotCompile, GEPACompile].freeze
  end
end
