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

    # Every optimizer's options and its compile's, which a compile request takes.
    OPTIMIZER_OPTIONS = [LabeledFewShotOptions, BootstrapFewShotOptions].freeze
    COMPILE_OPTIONS = [LabeledFewShotCompile, BootstrapFewShotCompile].freeze
  end
end
