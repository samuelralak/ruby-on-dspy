# frozen_string_literal: true

module Parity
  module Cases
    TICKETS = File.join(Support::ROOT, "spec", "fixtures", "data", "tickets.csv")

    # Data: PythonRandom's and train_test_split's orders, equal Python's, and a fixture CSV through from_csv.
    DATA = [
      Case.new(
        name: "PythonRandom and train_test_split, in Python's orders",
        reference: "data.drawn",
        program: -> { Programs::Drawn.new },
        runs: [Run.new(inputs: {})],
        controls: [Control.new(name: "another seed", reference: "data.drawn.seed", differs: "gave other outcomes")]
      ),
      Case.new(
        name: "a fixture CSV through from_csv",
        reference: "data.csv",
        program: -> { Programs::FromCsv.new },
        runs: [Run.new(inputs: { path: TICKETS })],
        loads_data: true,
        controls: [
          Control.new(name: "the fields taken otherwise", reference: "data.csv.fields", differs: "gave other outcomes")
        ]
      )
    ].freeze
  end
end
