# frozen_string_literal: true

module DSPyRb
  # DSPy's ChainOfThought: DSPyRb::ChainOfThought[signature, reasoning: :written].
  class ChainOfThought < Predict
    attribute? :reasoning, Wire::Types::Strict::Symbol.enum(:written)

    # DSPy holds its leaf at `predict` (dspy/predict/chain_of_thought.py:54).
    def component_name(name) = "#{name}.predict"

    private

    def description = super.new({ kind: "chain_of_thought", reasoning: reasoning&.to_s }.compact)
  end
end
