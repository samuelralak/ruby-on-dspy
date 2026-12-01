# frozen_string_literal: true

module DSPyRb
  # DSPy's SIMBA, which adds demos and its prompt model's rules from runs whose scores differ: DSPyRb::SIMBA[metric:].
  class SIMBA < Optimizer
    OPTIONS = Wire::SIMBAOptions
    COMPILING = Wire::SIMBACompile

    private

    # A Module's source, as its rule strategy reads a Python program's class (dspy/teleprompt/simba_utils.py:144).
    def source(student, _compiling)
      Source.text(student) if student.is_a?(Module)
    end
  end
end
