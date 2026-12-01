# frozen_string_literal: true

module DSPyRb
  # DSPy's MIPROv2, which proposes instructions and picks them with demos by trials: DSPyRb::MIPROv2[metric:, auto:].
  class MIPROv2 < Optimizer
    OPTIONS = Wire::MIPROv2Options
    COMPILING = Wire::MIPROv2Compile
  end
end
