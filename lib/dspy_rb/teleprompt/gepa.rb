# frozen_string_literal: true

module DSPyRb
  # DSPy's GEPA, which evolves each predictor's instructions from the metric's feedback: DSPyRb::GEPA[metric:, auto:].
  class GEPA < Optimizer
    OPTIONS = Wire::GEPAOptions
    COMPILING = Wire::GEPACompile
  end
end
