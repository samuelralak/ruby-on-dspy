# frozen_string_literal: true

module DSPyRb
  # DSPy's BootstrapFewShotWithOptuna, picking bootstrapped demos by trials: compile(program, trainset:, max_demos:).
  class BootstrapFewShotWithOptuna < Optimizer
    OPTIONS = Wire::BootstrapFewShotWithOptunaOptions
    COMPILING = Wire::BootstrapFewShotWithOptunaCompile
  end
end
