# frozen_string_literal: true

require_relative "cases/replies"
require_relative "cases/fields"
require_relative "cases/instructions"
require_relative "cases/kinds"
require_relative "cases/adapters"
require_relative "cases/lms"
require_relative "cases/programs"

# Every case: each rule with a mistake it must catch, every type, kind and adapter, the instruction forms,
# programs, the value table, threads, and a key from the environment.
module Parity
  CASES = [
    *Cases::FIELDS,
    *Cases::INSTRUCTIONS,
    *Cases::KINDS,
    *Cases::ADAPTERS,
    *Cases::LMS,
    *Cases::PROGRAMS
  ].freeze
end
