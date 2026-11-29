# frozen_string_literal: true

module DSPyRb
  # DSPy's ChainOfThought: DSPyRb::ChainOfThought[signature, reasoning: :written].
  class ChainOfThought < Predict
    # Written reasoning, or DSPy's own when left out.
    def self.[](signature, instructions: nil, reasoning: nil, demos: nil)
      reasoning = Wire::Types::Strict::Symbol.enum(:written).optional[reasoning]&.to_s

      built(signature, kind: "chain_of_thought", instructions:, demos:, reasoning:)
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
