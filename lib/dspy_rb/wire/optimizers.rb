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

    # Every optimizer's options and its compile's, which a compile request takes.
    OPTIMIZER_OPTIONS = [LabeledFewShotOptions].freeze
    COMPILE_OPTIONS = [LabeledFewShotCompile].freeze
  end
end
