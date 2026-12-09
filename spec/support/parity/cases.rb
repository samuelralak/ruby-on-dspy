# frozen_string_literal: true

require_relative "cases/replies"
require_relative "cases/fields"
require_relative "cases/instructions"
require_relative "cases/kinds"
require_relative "cases/decisions"
require_relative "cases/adapters"
require_relative "cases/lms"
require_relative "cases/programs"
require_relative "cases/demos"
require_relative "cases/tools"
require_relative "cases/react"
require_relative "cases/history"
require_relative "cases/rollouts"
require_relative "cases/evaluate"
require_relative "cases/media"
require_relative "cases/data"
require_relative "cases/generation"
require_relative "cases/dummies"
require_relative "cases/few_shot_optimizers"
require_relative "cases/step_lms"
require_relative "cases/instruction_optimizers"
require_relative "cases/state"
require_relative "cases/records"

# Every parity case, each rule with a mistake it must catch.
module Parity
  CASES = [
    *Cases::FIELDS,
    *Cases::INSTRUCTIONS,
    *Cases::KINDS,
    *Cases::DECISIONS,
    *Cases::ADAPTERS,
    *Cases::LMS,
    *Cases::PROGRAMS,
    *Cases::DEMOS,
    *Cases::TOOLS,
    *Cases::REACT,
    *Cases::HISTORY,
    *Cases::MEDIA,
    *Cases::ROLLOUTS,
    *Cases::EVALUATE,
    *Cases::DATA,
    *Cases::GENERATION,
    *Cases::DUMMIES,
    *Cases::FEW_SHOT_OPTIMIZERS,
    *Cases::STEP_LMS,
    *Cases::INSTRUCTION_OPTIMIZERS,
    *Cases::STATE,
    *Cases::RECORDS
  ].freeze
end
