# frozen_string_literal: true

module Parity
  module Cases
    MADE = Run.new(inputs: { contact: Support::Records::Contact.new(name: "Ana", stars: 4, urgency: "high") })
    WIDENED = Control.new(
      name: "a dict of a whole number for a float",
      reference: "records.normalize.int",
      warns: ["Type mismatch for field 'contact'"]
    )
    QUOTE = { name: "quote_fare", args: { date: { day: 1 } } }.freeze
    GIVEN_BACK = Control.new(name: "a dict of a whole number given back for a float", reference: "records.quote.int")

    # A Ruby-made record, its Integer widened, into a predictor and back; a Ruby tool's record argument and return.
    RECORDS = [
      *ADAPTED.map do |adapter, by, _native|
        Case.new(
          {
            name: "a Ruby-made record into a predictor and its record back under #{by}",
            reference: "records.normalize",
            program: -> { DSPyRb::Predict[Support::Records::Normalize] },
            runs: [MADE],
            script: [{ fields: { clean: Support::Records::CLEAN } }],
            adapter:,
            controls: adapter ? [] : [WIDENED]
          }.compact
        )
      end,
      *ADAPTED.first(2).map do |adapter, by, native|
        Case.new(
          name: "a Ruby tool's record argument and its record back under #{by}",
          reference: "records.quote",
          program: -> { Programs.react(Support::Records::QuoteFare) },
          runs: [Run.new(inputs: { question: "Fare on the first?" })],
          script: [turn([{ name: "submit", args: { answer: "200" } }], match: "USD", native:), turn([QUOTE], native:)],
          adapter:,
          controls: native ? [GIVEN_BACK] : []
        )
      end
    ].freeze
  end
end
