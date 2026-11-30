# frozen_string_literal: true

module DSPyRb
  module Wire
    # DSPyRb::Example as it crosses: every field in order, dspy_ ones too, and its input keys once they are set.
    class Example < Shape
      attribute :record, Types::Values
      attribute? :input_keys, Types::Strict::Array.of(Types::Name)
    end

    # What a metric gave: a value, or a prediction's outputs, which DSPy sums by their score.
    class Score < Shape
      attribute? :value, Types::JsonValue
      attribute? :prediction, Types::Values
    end

    # A predictor's state by its name: its raw instructions when they changed, and its demos.
    class PredictorState < Shape
      attribute :name, Types::Name
      attribute? :instructions, Types::Text
      attribute :demos, Types::Strict::Array.of(Example)
    end

    # What a compile or a load gave: each predictor DSPy's optimizers see, and whether DSPy marked it compiled.
    class ProgramState < Shape
      attribute :predictors, Types::Strict::Array.of(PredictorState)
      attribute :compiled, Types::Strict::Bool
    end

    # One example's outputs, empty when its row failed, and its score, as DSPy's EvaluationResult.results holds them.
    class Result < Shape
      attribute :prediction, Types::Values
      attribute :score, Score
    end
  end
end
