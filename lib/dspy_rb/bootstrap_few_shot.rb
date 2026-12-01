# frozen_string_literal: true

module DSPyRb
  # DSPy's BootstrapFewShot, demos from the teacher's runs the metric passes: DSPyRb::BootstrapFewShot[metric:].
  class BootstrapFewShot < Optimizer
    OPTIONS = Wire::BootstrapFewShotOptions
    COMPILING = Wire::BootstrapFewShotCompile
  end
end
