# frozen_string_literal: true

module Parity
  module Cases
    QUESTION = { question: "Why does the sea rise?" }.freeze

    # Programs: varied replies, an empty retrieval, a failure midway, and calls on threads.
    PROGRAMS = [
      Case.new(
        name: "a program with varied replies",
        reference: "program",
        program: -> { Programs::TwoStep.new },
        runs: [
          Run.new(
            inputs: QUESTION,
            texts: {
              "generate_query" => "Write the shortest search query.",
              "answer.predict" => "Answer from the passages only."
            }
          )
        ],
        script: [
          { match: "passages", fields: { reasoning: "The passages say so.", answer: "The Moon" } },
          { fields: { query: "tides" } }
        ]
      ),
      Case.new(
        name: "a program whose retrieval comes back empty",
        reference: "program",
        program: -> { Programs::TwoStep.new },
        runs: [Run.new(inputs: QUESTION)],
        script: [
          { match: "passages", fields: { reasoning: "Nothing came back.", answer: "Unknown" } },
          { fields: { query: "nothing" } }
        ]
      ),
      Case.new(
        name: "a program failing midway",
        reference: "program",
        program: -> { Programs::TwoStep.new },
        runs: [Run.new(inputs: QUESTION)],
        script: [{ match: "passages", status: 500 }, { fields: { query: "tides" } }]
      ),
      Case.new(
        name: "sixteen calls on eight threads, each with its own text",
        gated: true,
        reference: "threads",
        program: -> { Programs::Single.new },
        runs: 16.times.map do |n|
          Run.new(inputs: { question: "Question #{n}?" }, texts: { "answer" => "Answer number #{n}." })
        end,
        script: ANSWERED
      )
    ].freeze
  end
end
