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
      ),
      Case.new(
        name: "A ReAct over a photo bootstrapped with its pictures, its file saved, then loaded and called",
        reference: "state.stored",
        program: -> { Programs::Stored.new },
        runs: [Run.new(inputs: {})],
        script: [turn(SUBMIT, match: "shelf.png"), turn([{ name: "shelf", args: {} }])],
        adapter: DSPyRb::Adapter.chat,
        controls: [
          Control.new(
            name: "the pictures given as their fields, so none is bootstrapped",
            reference: "state.stored.fields",
            differs: "made 4 requests, not 3"
          )
        ]
      )
    ].freeze
  end
end
