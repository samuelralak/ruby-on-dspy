# frozen_string_literal: true

module DSPyRb
  module Wire
    # One message a call sent or received.
    class Message < Shape
      attribute :role, Types::Name
      attribute :text, Types::Text
      attribute? :thinking, Types::Text
    end

    # DSPy's counts: prompt tokens include cache reads and writes, completion tokens reasoning.
    class Usage < Shape
      attribute :prompt_tokens, Types::Count
      attribute :completion_tokens, Types::Count
      attribute :cached_tokens, Types::Count
      attribute :cache_creation_tokens, Types::Count
      attribute :reasoning_tokens, Types::Count
    end

    # What a call was sent with.
    class Settings < Shape
      attribute? :temperature, Types::Number
      attribute? :max_tokens, Types::Count
      attribute? :reasoning_effort, Types::Name
      attribute? :thinking_budget, Types::Count
    end

    # A Python exception, its message scrubbed.
    class Failure < Shape
      attribute :ancestry, Types::Strict::Array.of(Types::Name)
      attribute :message, Types::Text
      attribute :retryable, Types::Strict::Bool
    end

    # DSPyRb::Call: one model call, as it completed or failed.
    class Call < Shape
      attribute? :component, Types::Name

      # Byte for byte: what identifies the text a tuner sent; absent for a direct call, which no predictor makes.
      attribute? :instruction, Types::Text
      attribute :model, Types::Name
      attribute? :response_model, Types::Name
      attribute :messages, Types::Strict::Array.of(Message)
      attribute? :usage, Usage
      attribute :settings, Settings
      attribute :cache_hit, Types::Strict::Bool
      attribute :duration_ms, Types::Count
      attribute :outcome, Types::Strict::String.enum("completed", "failed")
      attribute? :error, Failure

      # DSPy's own figure in US dollars, as its history entry holds it (dspy/clients/execution.py:562); absent when
      # DSPy knows no price.
      attribute? :cost, Types::Number

      # Where that figure comes from, or why there is none, as the entry holds it (dspy/clients/execution.py:565-566,
      # dspy/clients/costs.py): reported, estimated from a price list, or unknown with a reason; absent when DSPy gives
      # none.
      attribute? :cost_details, Types::Values
    end
  end
end
