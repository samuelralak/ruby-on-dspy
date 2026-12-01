# frozen_string_literal: true

module DSPyRb
  # DSPy's LabeledFewShot, demos drawn from the trainset, no model called: DSPyRb::LabeledFewShot[k: 4].compile(...).
  class LabeledFewShot < Optimizer
    OPTIONS = Wire::LabeledFewShotOptions
    COMPILING = Wire::LabeledFewShotCompile

    private

    # It calls no model, so each row is a demo, never a call's inputs (dspy/teleprompt/vanilla.py:10-25).
    def refuse_reserved(*); end
  end
end
