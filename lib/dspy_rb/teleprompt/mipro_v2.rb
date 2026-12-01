# frozen_string_literal: true

module DSPyRb
  # DSPy's MIPROv2, which proposes instructions and picks them with demos by trials: DSPyRb::MIPROv2[metric:, auto:].
  class MIPROv2 < Optimizer
    OPTIONS = Wire::MIPROv2Options
    COMPILING = Wire::MIPROv2Compile

    private

    # A Module's source, as its program-aware proposer reads a Python one's (dspy/propose/grounded_proposer.py:284-291).
    def source(student, compiling)
      Source.text(student) if student.is_a?(Module) && compiling.program_aware_proposer != false
    end
  end
end
