# frozen_string_literal: true

module Conformance
  # conformance:live cannot start: a provider's key, or a file a case reads, is missing, and nothing has run.
  class Missing < StandardError; end

  # A live evaluate with rows that failed or did not parse, as DSPy scores them (dspy/evaluate/evaluate.py:181).
  class RowsFailed < StandardError; end
end
