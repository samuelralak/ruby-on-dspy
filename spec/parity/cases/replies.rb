# frozen_string_literal: true

module Parity
  # The parity cases, by what they check.
  module Cases
    # The question most cases ask, and the replies scripted for it.
    HAMLET = [Run.new(inputs: { question: "Who wrote Hamlet?" })].freeze
    ANSWERED = [{ fields: { answer: "Shakespeare" } }].freeze
    REASONED = [{ fields: { reasoning: "It is a play of his.", answer: "Shakespeare" } }].freeze
  end
end
