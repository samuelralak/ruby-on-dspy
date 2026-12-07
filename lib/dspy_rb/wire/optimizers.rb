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

    # DSPy's MIPROv2 options (dspy/teleprompt/mipro_optimizer_v2.py:61-79), by its name; left out, DSPy's default.
    class MIPROv2Options < Shape
      attribute :name, kind_type("mipro_v2")
      attribute :metric, Metric | RubyMetric
      attribute? :prompt_model, LM | DummyLM
      attribute? :task_model, LM | DummyLM
      attribute? :teacher_settings, TeacherSettings
      attribute? :max_bootstrapped_demos, Types::Strict::Integer.meta(dspy_default: 4)
      attribute? :max_labeled_demos, Types::Strict::Integer.meta(dspy_default: 4)
      attribute? :auto, Types::Strict::String.enum("light", "medium", "heavy").meta(dspy_default: "light")
      attribute? :num_candidates, Types::Strict::Integer
      attribute? :num_threads, Types::Strict::Integer
      attribute? :max_errors, Types::Strict::Integer
      attribute? :seed, Types::Strict::Integer.meta(dspy_default: 9)
      attribute? :init_temperature, Types::Number.meta(dspy_default: 1.0)
      attribute? :verbose, Types::Strict::Bool.meta(dspy_default: false)
      attribute? :track_stats, Types::Strict::Bool.meta(dspy_default: true)

      # The folder DSPy saves each program it scores to, as JSON (dspy/teleprompt/utils.py:210-229).
      attribute? :log_dir, Types::Path
      attribute? :metric_threshold, Types::Number

      # nil gives None: no auto, for budgets set by hand, and an unseeded run (mipro_optimizer_v2.py:154-171).
      attribute? :none, Types::Strict::Array.of(Types::Strict::String.enum("auto", "seed"))
    end

    # What MIPROv2's compile takes beside the student and trainset (dspy/teleprompt/mipro_optimizer_v2.py:109-130).
    class MIPROv2Compile < Shape
      attribute :name, kind_type("mipro_v2")
      attribute? :teacher, Predictor | RubyProgram
      attribute? :valset, Types::Strict::Array.of(Example)
      attribute? :num_trials, Types::Strict::Integer
      attribute? :max_bootstrapped_demos, Types::Strict::Integer
      attribute? :max_labeled_demos, Types::Strict::Integer
      attribute? :seed, Types::Strict::Integer
      attribute? :minibatch, Types::Strict::Bool.meta(dspy_default: true)
      attribute? :minibatch_size, Types::Strict::Integer.meta(dspy_default: 35)
      attribute? :minibatch_full_eval_steps, Types::Strict::Integer.meta(dspy_default: 5)
      attribute? :program_aware_proposer, Types::Strict::Bool.meta(dspy_default: true)
      attribute? :data_aware_proposer, Types::Strict::Bool.meta(dspy_default: true)
      attribute? :view_data_batch_size, Types::Strict::Integer.meta(dspy_default: 10)
      attribute? :tip_aware_proposer, Types::Strict::Bool.meta(dspy_default: true)
      attribute? :fewshot_aware_proposer, Types::Strict::Bool.meta(dspy_default: true)

      # true is refused by DSPy itself, before any call (mipro_optimizer_v2.py:131-136).
      attribute? :requires_permission_to_run, Types::Strict::Bool
      attribute? :provide_traceback, Types::Strict::Bool
    end

    # DSPy's BootstrapFewShotWithOptuna options (dspy/teleprompt/teleprompt_optuna.py:21-30), by its name.
    class BootstrapFewShotWithOptunaOptions < Shape
      attribute :name, kind_type("bootstrap_few_shot_with_optuna")
      attribute :metric, Metric | RubyMetric
      attribute? :teacher_settings, TeacherSettings
      attribute? :max_bootstrapped_demos, Types::Strict::Integer.meta(dspy_default: 4)
      attribute? :max_labeled_demos, Types::Strict::Integer.meta(dspy_default: 16)
      attribute? :max_rounds, Types::Strict::Integer.meta(dspy_default: 1)
      attribute? :num_candidate_programs, Types::Strict::Integer.meta(dspy_default: 16)
      attribute? :num_threads, Types::Strict::Integer
    end

    # What its compile takes beside the student and trainset (dspy/teleprompt/teleprompt_optuna.py:68).
    class BootstrapFewShotWithOptunaCompile < Shape
      attribute :name, kind_type("bootstrap_few_shot_with_optuna")
      attribute? :teacher, Predictor | RubyProgram
      attribute :max_demos, Types::Strict::Integer
      attribute? :valset, Types::Strict::Array.of(Example)
    end

    # DSPy's BootstrapFewShotWithRandomSearch options (dspy/teleprompt/random_search.py:28-40), by its name.
    class BootstrapFewShotWithRandomSearchOptions < Shape
      attribute :name, kind_type("bootstrap_few_shot_with_random_search")
      attribute :metric, Metric | RubyMetric
      attribute? :teacher_settings, TeacherSettings
      attribute? :max_bootstrapped_demos, Types::Strict::Integer.meta(dspy_default: 4)
      attribute? :max_labeled_demos, Types::Strict::Integer.meta(dspy_default: 16)
      attribute? :max_rounds, Types::Strict::Integer.meta(dspy_default: 1)
      attribute? :num_candidate_programs, Types::Strict::Integer.meta(dspy_default: 16)
      attribute? :num_threads, Types::Strict::Integer
      attribute? :max_errors, Types::Strict::Integer

      # Numbers a score is compared with by >= (random_search.py:146; bootstrap.py:210-211).
      attribute? :stop_at_score, Types::Number
      attribute? :metric_threshold, Types::Number
    end

    # What its compile takes beside the student and trainset (dspy/teleprompt/random_search.py:57).
    class BootstrapFewShotWithRandomSearchCompile < Shape
      attribute :name, kind_type("bootstrap_few_shot_with_random_search")
      attribute? :teacher, Predictor | RubyProgram
      attribute? :valset, Types::Strict::Array.of(Example)

      # The candidates' seeds to run, from -3, in any Enumerable, as DSPy takes any iterable (random_search.py:61-76).
      attribute?(
        :restrict,
        Types::Strict::Array.of(Types::Strict::Integer).constructor { _1.is_a?(::Enumerable) ? _1.to_a : _1 }
      )
      attribute? :labeled_sample, Types::Strict::Bool.meta(dspy_default: true)
    end

    # DSPy's SIMBA options (dspy/teleprompt/simba.py:29-43), by its name; left out, DSPy's default.
    class SIMBAOptions < Shape
      attribute :name, kind_type("simba")

      # It may get no prediction, where the program raised (dspy/teleprompt/simba_utils.py:37-49).
      attribute :metric, Metric | RubyMetric
      attribute? :bsize, Types::Strict::Integer.meta(dspy_default: 32)
      attribute? :num_candidates, Types::Strict::Integer.meta(dspy_default: 6)
      attribute? :max_steps, Types::Strict::Integer.meta(dspy_default: 8)
      attribute? :max_demos, Types::Strict::Integer.meta(dspy_default: 4)
      attribute? :prompt_model, LM | DummyLM
      attribute? :teacher_settings, TeacherSettings
      attribute? :demo_input_field_maxlen, Types::Strict::Integer.meta(dspy_default: 100_000)
      attribute? :num_threads, Types::Strict::Integer
      attribute? :temperature_for_sampling, Types::Number.meta(dspy_default: 0.2)
      attribute? :temperature_for_candidates, Types::Number.meta(dspy_default: 0.2)
    end

    # What SIMBA's compile takes beside the student and trainset (dspy/teleprompt/simba.py:86-92).
    class SIMBACompile < Shape
      attribute :name, kind_type("simba")
      attribute? :seed, Types::Strict::Integer.meta(dspy_default: 0)

      # nil gives None, an unseeded run, where leaving it out gives DSPy's 0 (simba.py:108-109).
      attribute? :none, Types::Strict::Array.of(Types::Strict::String.enum("seed"))
    end

    # DSPy's ReAnchor options (dspy/teleprompt/reanchor/reanchor.py:40), by its name; left out, DSPy's default.
    class ReAnchorOptions < Shape
      attribute :name, kind_type("re_anchor")

      # One taking an example and a prediction, giving a number or a Prediction with a score (reanchor.py:29-30).
      attribute :metric, Metric | RubyMetric
      attribute? :num_threads, Types::Strict::Integer

      # The folder DSPy writes report.json to (reanchor.py:80-82).
      attribute? :log_dir, Types::Path

      # true refuses a model that caches no answers, as a DummyLM never does (reanchor.py:62-67, utils/dummies.py:89).
      attribute? :require_cache, Types::Strict::Bool.meta(dspy_default: true)
    end

    # What ReAnchor's compile takes beside the student and trainset (dspy/teleprompt/reanchor/reanchor.py:48).
    class ReAnchorCompile < Shape
      attribute :name, kind_type("re_anchor")
      attribute? :valset, Types::Strict::Array.of(Example)
    end

    # Every optimizer's options and its compile's, which a compile request takes.
    OPTIMIZER_OPTIONS = [
      LabeledFewShotOptions,
      BootstrapFewShotOptions,
      GEPAOptions,
      MIPROv2Options,
      BootstrapFewShotWithOptunaOptions,
      BootstrapFewShotWithRandomSearchOptions,
      SIMBAOptions,
      ReAnchorOptions
    ].freeze

    COMPILE_OPTIONS = [
      LabeledFewShotCompile,
      BootstrapFewShotCompile,
      GEPACompile,
      MIPROv2Compile,
      BootstrapFewShotWithOptunaCompile,
      BootstrapFewShotWithRandomSearchCompile,
      SIMBACompile,
      ReAnchorCompile
    ].freeze
  end
end
