# frozen_string_literal: true

module DSPyRb
  # DSPy's BootstrapFewShotWithRandomSearch, keeping the best on the valset of several bootstrapped sets of demos.
  class BootstrapFewShotWithRandomSearch < Optimizer
    OPTIONS = Wire::BootstrapFewShotWithRandomSearchOptions
    COMPILING = Wire::BootstrapFewShotWithRandomSearchCompile
  end
end
