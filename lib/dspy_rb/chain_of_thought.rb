# frozen_string_literal: true

module DSPyRb
  # DSPy's ChainOfThought: DSPyRb::ChainOfThought[signature, reasoning: :written].
  class ChainOfThought < Predict
    # Written reasoning, or DSPy's own when left out.
    def self.[](signature, instructions: nil, reasoning: nil, demos: nil)
      raise Error, "#{name} takes reasoning: :written, or none" unless [nil, :written].include?(reasoning)

      built(signature, kind: "chain_of_thought", instructions:, demos:, reasoning: reasoning&.to_s)
    end

    def reasoning
      predictor.reasoning&.to_sym
    end

    # DSPy holds its leaf at `predict` (dspy/predict/chain_of_thought.py:54).
    def component_name(name)
      "#{name}.predict"
    end
  end
end
