# frozen_string_literal: true

module Conformance
  # Each page's cases, beside its translation in examples/.
  module Cases
    # A ReAct turn's reply: its thought, and each tool call by name and arguments, which the stand-in makes natively.
    def self.turn(thought, *calls, match: "")
      { match:, fields: { next_thought: thought }, tool_calls: calls.map { |name, args| { name:, args: } } }
    end
  end
end

Dir[File.join(__dir__, "examples", "*.rb")].each { require _1 }

# The first conformance cases: the docs examples that need nothing beyond the gem (design 5.4), 39 of them.
module Conformance
  CASES = [
    *Cases::API_EXAMPLE,
    *Cases::API_ANSWER_EXACT_MATCH,
    *Cases::API_ANSWER_PASSAGE_MATCH,
    *Cases::API_TOOL,
    *Cases::HOME,
    *Cases::DIVING_DEEPER_TOOLS,
    *Cases::DIVING_DEEPER_REACT,
    *Cases::CHEATSHEET,
    *Cases::DATA_HANDLING_EXAMPLES,
    *Cases::TUTORIALS_RAG
  ].freeze
end
