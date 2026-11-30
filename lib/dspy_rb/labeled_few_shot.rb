# frozen_string_literal: true

module DSPyRb
  # DSPy's LabeledFewShot, demos drawn from the trainset, no model called: DSPyRb::LabeledFewShot[k: 4].compile(...).
  class LabeledFewShot < Optimizer
    OPTIONS = Wire::LabeledFewShotOptions
    COMPILING = Wire::LabeledFewShotCompile
  end
end
