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

    # One way a call went out other than asked, as DSPy records it (dspy/_vendor/lm15/adaptation.py:63-83).
    class Adaptation < Shape
      attribute :field, Types::Name
      attribute :action, Types::Name
      attribute :reason, Types::Text
      attribute? :asked, Types::JsonValue
      attribute? :applied, Types::JsonValue
    end

    # A Python exception, its message scrubbed.
    class Failure < Shape
      attribute :ancestry, Types::Strict::Array.of(Types::Name)
      attribute :message, Types::Text
      attribute :retryable, Types::Strict::Bool
    end

    # DSPyRb::PendingCall: one model call as its gates see it, before it is sent.
    class PendingCall < Shape
      named_in "DSPyRb"

      # The id its Call carries once it is sent.
      attribute :id, Types::Name
      attribute? :component, Types::Name
      attribute :model, Types::Name
      attribute :messages, Types::Strict::Array.of(Message)
      attribute :settings, Settings

      # What the gem changed, or knows the engine drops, by DSPy's model list; absent with none.
      attribute? :adaptations, Types::Strict::Array.of(Adaptation)

      # The candidates DSPy asks for, each a request of its own (clients/execution.py:65-71).
      attribute :n, Types::Count

      # The call it would have been, for its listeners once it is known never to go: unsent, at no cost.
      def unsent
        Call.new(**attributes.except(:n), cache_hit: false, duration_ms: 0, outcome: "unsent", cost: 0.0)
      end
    end

    # DSPyRb::Call: one model call, as it completed or failed, or one its gates saw that was never sent.
    class Call < Shape
      named_in "DSPyRb"

      # A UUID made as the call reaches DSPy's send point, unique across processes and restarts.
      attribute :id, Types::Name
      attribute? :component, Types::Name

      # Byte for byte: what identifies the text a tuner sent; absent for a direct call, which no predictor makes.
      attribute? :instruction, Types::Text
      attribute :model, Types::Name
      attribute? :response_model, Types::Name
      attribute :messages, Types::Strict::Array.of(Message)
      attribute? :usage, Usage
      attribute :settings, Settings

      # The gem's changes and lm15's own, as DSPy's history holds them (clients/execution.py:567-569); absent with none.
      attribute? :adaptations, Types::Strict::Array.of(Adaptation)
      attribute :cache_hit, Types::Strict::Bool
      attribute :duration_ms, Types::Count
      attribute :outcome, Types::Strict::String.enum("completed", "failed", "unsent")
      attribute? :error, Failure

      # DSPy's figure in US dollars, as its history holds it (dspy/clients/execution.py:562); absent with no price.
      attribute? :cost, Types::Number

      # Where that figure comes from, or why there is none, as DSPy's history holds it (clients/execution.py:565-566).
      attribute? :cost_details, Types::Values
    end
  end
end
