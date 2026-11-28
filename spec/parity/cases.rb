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

# Every case: each rule with a mistake it must catch, every type, kind and adapter, the instruction forms,
# programs, demos, the value table, threads, a key from the environment, Ruby tools and ReAct, and Evaluate.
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
    *Cases::EVALUATE
  ].freeze
end
