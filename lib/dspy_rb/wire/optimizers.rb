# frozen_string_literal: true

module DSPyRb
  module Wire
    # DSPy's LabeledFewShot options (dspy/teleprompt/vanilla.py:7-8), by its name; left out, DSPy's default.
    class LabeledFewShotOptions < Shape
      attribute :name, kind_type("labeled_few_shot")

      # Any Integer, as DSPy takes it: one it cannot sample raises, and a slice takes a negative one (vanilla.py:20-23).
      attribute? :k, Types::Strict::Integer
    end

    # What LabeledFewShot's compile takes beside the student and trainset (dspy/teleprompt/vanilla.py:10), by its name.
    class LabeledFewShotCompile < Shape
      attribute :name, kind_type("labeled_few_shot")
      attribute? :sample, Types::Strict::Bool
    end
  end
end
