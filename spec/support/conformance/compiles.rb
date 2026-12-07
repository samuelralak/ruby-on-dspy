# frozen_string_literal: true

require_relative "../programs"
require_relative "../parity/parity"

module Conformance
  # conformance:live's compile cases: DSPy's optimizers over the parity programs, each with its case's small budget.
  module Compiles
    CASES = [*Parity::Cases::FEW_SHOT_OPTIMIZERS, *Parity::Cases::INSTRUCTION_OPTIMIZERS].freeze

    # Why a case failed on the LM in force, or nil: any error but the ledger's Over, which ends the run.
    def self.failure(kase)
      kase.runs.each { kase.program.call.call(**_1.inputs) }

      nil
    rescue Ledger::Over
      raise
    rescue StandardError => e
      "#{e.class}: #{e.message}"
    end
  end
end
