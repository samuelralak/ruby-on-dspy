# frozen_string_literal: true

module Parity
  # Ruby's side of the cases, written as a user writes it; reference.py writes the same programs in Python.
  module Programs
    PASSAGES = {
      "tides" => ["The Moon's pull raises the sea.", "Most coasts see two tides a day."],
      "nothing" => []
    }.freeze

    # Fields in an order of their own.
    class Order < DSPyRb::Signature
      input :topic
      input :audience
      output :title
      output :summary
    end

    # A description on some fields only.
    class Described < DSPyRb::Signature
      input :ticket, desc: "The customer's own words."
      output :category
      output :urgency, desc: "low, medium or high"
    end

    # Every type a field may name.
    class Typed < DSPyRb::Signature
      input :text, String
      input :count, Integer
      input :ratio, Float
      input :urgent, DSPyRb::Types::Boolean
      input :tags, DSPyRb::Types::List[String]
      input :scores, DSPyRb::Types::Dict[String, Integer]
      input :note, DSPyRb::Types::Optional[String]
      output :label, DSPyRb::Types::Literal["billing", "bug", "other"]
      output :confidence, Float
    end

    # Instructions given in the signature.
    class Given < DSPyRb::Signature
      instructions "Answer in one word."
      input :question
      output :answer
    end

    # The value table's fields.
    class Values < DSPyRb::Signature
      input :text, String
      input :empty, String
      input :count, Integer
      input :big, Integer
      input :ratio, Float
      input :tiny, Float
      input :flag, DSPyRb::Types::Boolean
      input :off, DSPyRb::Types::Boolean
      input :missing, DSPyRb::Types::Optional[String]
      input :items, DSPyRb::Types::List[String]
      input :nested, DSPyRb::Types::Dict[String, DSPyRb::Types::List[Integer]]
      output :echo
    end

    # A search query for a question.
    class Query < DSPyRb::Signature
      input :question
      output :query
    end

    # An answer from passages.
    class Answer < DSPyRb::Signature
      input :question
      input :passages, DSPyRb::Types::List[String]
      output :answer
    end

    # A question and its context, for demos.
    class QA < DSPyRb::Signature
      input :question
      input :context, DSPyRb::Types::List[String]
      output :answer
    end

    # Demos complete, with extra fields, with dspy_ fields and missing one, and with an empty list.
    DEMOS = [
      DSPyRb::Example[question: "Capital of Italy?", context: ["Rome is Italy's capital."], answer: "Rome"]
        .with_inputs(:question, :context),
      DSPyRb::Example[
        question: "Capital of Spain?",
        context: ["Madrid."],
        answer: "Madrid",
        reasoning: "Spain's capital is Madrid.",
        augmented: true
      ],
      DSPyRb::Example[question: "Capital of Peru?", answer: "Lima", dspy_uuid: "u-1", dspy_split: "train"],
      DSPyRb::Example[question: "Capital of Chile?", context: [], answer: "Santiago"]
    ].freeze

    # One predictor, at `answer`.
    class Single < DSPyRb::Module
      def initialize
        super
        @answer = DSPyRb::Predict["question -> answer"]
      end

      def forward(question:) = @answer.call(question:)
    end

    # Both kinds: a Predict at `answer`, a ChainOfThought at `reason`.
    class Both < DSPyRb::Module
      def initialize
        super
        @answer = DSPyRb::Predict["question -> answer"]
        @reason = DSPyRb::ChainOfThought["question -> answer"]
      end

      def forward(question:)
        @answer.call(question:)
        @reason.call(question:)
      end
    end

    # A query, a retrieval in forward, then an answer from what came back.
    class TwoStep < DSPyRb::Module
      def initialize
        super
        @generate_query = DSPyRb::Predict[Query]
        @answer = DSPyRb::ChainOfThought[Answer]
      end

      def forward(question:)
        query = @generate_query.call(question:).query

        @answer.call(question:, passages: PASSAGES.fetch(query, []))
      end
    end
  end
end
