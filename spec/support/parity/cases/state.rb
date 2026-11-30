# frozen_string_literal: true

module Parity
  module Cases
    # A program's state saved, the file byte for byte Python's, then loaded into a program of its own and called.
    STATE = [
      Case.new(
        name: "A compiled program's state saved, then loaded into another and called",
        reference: "state.saved",
        program: -> { Programs.saved },
        runs: [Run.new(inputs: QUESTION)],
        script: [
          { match: "passages", fields: { reasoning: "The passages say so.", answer: "The Moon" } },
          { fields: { query: "tides" } }
        ],
        controls: [
          Control.new(
            name: "a field's prefix changed in the file",
            reference: "state.saved.prefix",
            differs: "gave other outcomes"
          ),
          Control.new(name: "the file never loaded", reference: "state.saved.unloaded"),
          Control.new(
            name: "the loaded program marked compiled",
            reference: "state.saved.marked",
            differs: "gave other outcomes"
          )
        ]
      )
    ].freeze
  end
end
