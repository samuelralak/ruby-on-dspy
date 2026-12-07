# frozen_string_literal: true

module Parity
  module Cases
    TICKET = [Run.new(inputs: { ticket: "The site is down." })].freeze

    # The model's evidence: how likely urgent is, and each category's chance.
    EVIDENCE = {
      urgent: { noul: 0.72 },
      category: { probabilities: { billing: 0.3, bug: 0.7 }, confidence: 0.6 }
    }.freeze

    # Triage's outputs opted in, by a predictor of `kind`: urgent past 0.8 by its criteria, category asked in words.
    def self.triaged(kind)
      kind[Support::Programs::Triage]
        .with_fields(urgent: { threshold: 0.8 }, category: { instructions: "Which team owns it?" })
        .with_criteria(:urgent, { "true" => "Nobody can use the site.", "false" => "Someone can still work." })
    end

    # Desk calibrated by ReAnchor on three tickets, the first alone urgent, on the case's LM, which caches nothing.
    def self.calibrated
      trainset = ["The site is down.", "Change my email.", "Add dark mode."].map.with_index do |ticket, index|
        DSPyRb::Example[ticket:, urgent: index.zero?].with_inputs(:ticket)
      end

      metric = ->(example, prediction) { example[:urgent] == prediction.urgent }

      Programs::Compiled.new(Programs::Desk.new, DSPyRb::ReAnchor[metric:, require_cache: false], trainset:)
    end

    # Native outputs DSPy decides once their settings opt them in.
    DECISIONS = [
      Case.new(
        name: "a Predict's decisions read by their settings, urgent's criteria shown",
        reference: "decisions",
        program: -> { triaged(DSPyRb::Predict) },
        runs: TICKET,
        script: [{ fields: EVIDENCE }],
        controls: [
          Control.new(
            name: "urgent's threshold left at DSPy's 0.5",
            reference: "decisions.threshold",
            differs: "gave other outcomes"
          ),
          Control.new(name: "urgent's criteria left out", reference: "decisions.criteria")
        ]
      ),
      Case.new(
        name: "a ChainOfThought's decisions beside its reasoning",
        reference: "decisions.chain_of_thought",
        program: -> { triaged(DSPyRb::ChainOfThought) },
        runs: TICKET,
        script: [{ fields: { reasoning: "Nobody can pay.", **EVIDENCE } }],
        controls: [Control.new(name: "a Predict in its place", reference: "decisions")]
      ),
      Case.new(
        name: "ReAnchor fitting a Module's threshold on three tickets, its criteria kept, then a call",
        gated: true,
        reference: "decisions.re_anchor",
        program: -> { calibrated },
        runs: TICKET,
        script: [
          { match: "The site is down.", fields: { urgent: { noul: 0.9 } } },
          { fields: { urgent: { noul: 0.6 } } }
        ],
        at_once: true,
        controls: [Control.new(name: "its criteria left out", reference: "decisions.re_anchor.uncriteria")]
      )
    ].freeze
  end
end
