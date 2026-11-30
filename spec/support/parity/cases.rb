# frozen_string_literal: true

require_relative "cases/replies"
require_relative "cases/fields"
require_relative "cases/instructions"
require_relative "cases/kinds"
require_relative "cases/adapters"
require_relative "cases/lms"
require_relative "cases/programs"
require_relative "cases/demos"
require_relative "cases/tools"
require_relative "cases/react"
require_relative "cases/evaluate"
require_relative "cases/data"
require_relative "cases/generation"
require_relative "cases/dummies"

# Every case: each rule with a mistake it must catch, every type, kind and adapter, the instruction forms,
# programs, demos, the value table, threads, a key from the environment, Ruby tools and ReAct, Evaluate, data, direct
# LM calls, and DSPy's DummyLM.
module Parity
  CASES = [
    *Cases::FIELDS,
    *Cases::INSTRUCTIONS,
    *Cases::KINDS,
    *Cases::ADAPTERS,
    *Cases::LMS,
    *Cases::PROGRAMS,
    *Cases::DEMOS,
    *Cases::TOOLS,
    *Cases::REACT,
    *Cases::EVALUATE,
    *Cases::DATA,
    *Cases::GENERATION,
    *Cases::DUMMIES
  ].freeze
end
