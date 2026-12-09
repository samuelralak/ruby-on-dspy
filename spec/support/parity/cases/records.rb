# frozen_string_literal: true

module Parity
  module Cases
    MADE = Run.new(inputs: { contact: Support::Records::Contact.new(name: "Ana", stars: 4, urgency: "high") })
    WIDENED = Control.new(
      name: "a dict of a whole number for a float",
      reference: "records.normalize.int",
      warns: ["Type mismatch for field 'contact'"]
    )

    # A Ruby-made record, its Integer widened, into a predictor and back.
    RECORDS = ADAPTED.map do |adapter, by, _native|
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
    end.freeze
  end
end
