# frozen_string_literal: true

module Parity
  module Cases
    VALUES = {
      text: "naïve café ☕ 日本 \"quoted\" \\ back",
      empty: "",
      count: 0,
      big: 9_007_199_254_740_993,
      ratio: 1.0,
      tiny: 1.0e-9,
      flag: true,
      off: false,
      missing: nil,
      items: [],
      nested: { "a" => [1, 2], "b" => [] }
    }.freeze

    # Fields in order, a description only when given, every type, and the value table.
    FIELDS = [
      Case.new(
        name: "fields keep their order",
        reference: "order",
        program: -> { DSPyRb::Predict[Programs::Order] },
        runs: [Run.new(inputs: { topic: "tides", audience: "children" })],
        script: [{ fields: { title: "Why the sea moves", summary: "The Moon pulls it." } }],
        controls: [Control.new(name: "fields in another order", reference: "order.swapped")]
      ),
      Case.new(
        name: "a description only when given",
        reference: "descriptions",
        program: -> { DSPyRb::Predict[Programs::Described] },
        runs: [Run.new(inputs: { ticket: "The export button crashes the app." })],
        script: [{ fields: { category: "bug", urgency: "high" } }],
        controls: [Control.new(name: "a missing description sent as None", reference: "descriptions.none_as_text")]
      ),
      Case.new(
        name: "every type",
        reference: "types",
        program: -> { DSPyRb::Predict[Programs::Typed] },
        runs: [
          Run.new(
            inputs: {
              text: "The export crashes.",
              count: 3,
              ratio: 0.5,
              urgent: true,
              tags: ["export"],
              scores: { "severity" => 2 },
              note: nil
            }
          )
        ],
        script: [{ fields: { label: "bug", confidence: 0.9 } }],
        controls: [
          Control.new(
            name: "a count typed as text",
            reference: "types.loose",
            warns: ["Type mismatch for field 'count'"]
          )
        ]
      ),
      Case.new(
        name: "the value table",
        reference: "values",
        program: -> { DSPyRb::Predict[Programs::Values] },
        runs: [Run.new(inputs: VALUES)],
        script: [{ fields: { echo: "seen" } }],
        controls: [
          Control.new(
            name: "a whole number for a float",
            runs: [Run.new(inputs: VALUES.merge(ratio: 1))],
            warns: ["Type mismatch for field 'ratio'"]
          )
        ]
      )
    ].freeze
  end
end
