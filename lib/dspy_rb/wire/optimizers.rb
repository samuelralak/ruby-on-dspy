# frozen_string_literal: true

module DSPyRb
  module Wire
    # DSPy's LabeledFewShot options (dspy/teleprompt/vanilla.py:7-8), by its name; left out, DSPy's default.
    class LabeledFewShotOptions < Shape
      attribute :name, kind_type("labeled_few_shot")

      # Any Integer, since DSPy refuses a count it cannot draw, a negative one too, with its own error.
      attribute? :k, Types::Strict::Integer
    end

    # What LabeledFewShot's compile takes beside the student and its trainset (dspy/teleprompt/vanilla.py:10).
    class LabeledFewShotCompile < Shape
      attribute? :sample, Types::Strict::Bool
    end
  end
end
