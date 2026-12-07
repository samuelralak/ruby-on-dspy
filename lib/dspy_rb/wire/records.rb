# frozen_string_literal: true

module DSPyRb
  module Wire
    # Where values hold one of DSPy's own types, which go back to it as such: the keys and indexes to it, and its type.
    class Typed < Shape
      attribute :path, Types::Strict::Array.of(Types::Strict::String | Types::Strict::Integer)
      attribute :type,
                Types::Strict::String.enum(
                  *%w[Reasoning History Image Audio File Prediction ToolCalls Noul Score Choice]
                )
    end

    # DSPyRb::Example as it crosses: every field in order, dspy_ ones too, and its input keys once they are set.
    class Example < Shape
      attribute :record, Types::Values
      attribute? :input_keys, Types::Strict::Array.of(Types::Name)
      attribute? :typed, Types::Strict::Array.of(Typed)
    end

    # What a metric gave: a value, or a prediction's outputs, which DSPy sums by their score.
    class MetricScore < Shape
      attribute? :value, Types::JsonValue
      attribute? :prediction, Types::Values
    end

    # A predictor's state by its name: its raw instructions and decision settings when they changed, and its demos.
    class PredictorState < Shape
      attribute :name, Types::Name
      attribute? :instructions, Types::Text
      attribute :demos, Types::Strict::Array.of(Example)

      # Each output's settings that changed, one DSPy dropped as nil, as Predict#with_fields takes them.
      attribute? :decisions, Types::Values
    end

    # What a compile or a load gave: each predictor DSPy's optimizers see, and whether DSPy marked it compiled.
    class ProgramState < Shape
      attribute :predictors, Types::Strict::Array.of(PredictorState)
      attribute :compiled, Types::Strict::Bool
    end

    # One example's outputs, empty when its row failed, and its score, as DSPy's EvaluationResult.results holds them.
    class Result < Shape
      attribute :prediction, Types::Values
      attribute? :typed, Types::Strict::Array.of(Typed)
      attribute :score, MetricScore
    end
  end
end
