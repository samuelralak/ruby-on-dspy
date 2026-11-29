# frozen_string_literal: true

module Parity
  module Cases
    RESHAPED = {
      "answer" => "\n  Answer plainly.\n\tKeep the tab.\n",
      "reason.predict" => "  Think it through.\n\n  Then answer.\n"
    }.freeze

    # Instructions none, given, DSPy's default sent back, and texts cleandoc would reshape.
    INSTRUCTIONS = [
      Case.new(
        name: "no instructions leaves DSPy's default",
        reference: "instructions_none",
        program: -> { DSPyRb::Predict["question -> answer"] },
        runs: HAMLET,
        script: ANSWERED
      ),
      Case.new(
        name: "instructions given in the signature",
        reference: "instructions_given",
        program: -> { DSPyRb::Predict[Programs::Given] },
        runs: HAMLET,
        script: ANSWERED,
        controls: [Control.new(name: "the instructions left out", reference: "instructions_given.default")]
      ),
      Case.new(
        name: "DSPy's default sent back as a text",
        reference: "instructions_default_back",
        program: -> { Programs::Single.new },
        runs: [
          Run.new(
            inputs: HAMLET.first.inputs,
            texts: { "answer" => "Given the fields `question`, produce the fields `answer`." }
          )
        ],
        script: ANSWERED
      ),
      Case.new(
        name: "texts inspect.cleandoc would reshape stay raw on every kind",
        reference: "instructions_reshaped",
        program: -> { Programs::Both.new },
        runs: [Run.new(inputs: HAMLET.first.inputs, texts: RESHAPED)],
        script: REASONED,
        controls: [
          # The adapters render either form alike; the raw text a tuner reads back is what differs.
          Control.new(
            name: "the texts applied before the signature is rebuilt",
            reference: "instructions_reshaped.first",
            differs: "gave other outcomes"
          )
        ]
      )
    ].freeze
  end
end
