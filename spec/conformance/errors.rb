# frozen_string_literal: true

module Conformance
  # conformance:live cannot start: a provider's key, or a file a case reads, is missing, and nothing has run.
  class Missing < StandardError; end

  # An evaluate on a real provider some of whose rows failed or did not parse, which DSPy scores as failure_score and
  # goes on from (dspy/evaluate/evaluate.py:181).
  class RowsFailed < StandardError; end
end
