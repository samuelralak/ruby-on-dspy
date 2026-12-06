# frozen_string_literal: true

# Sums up a support ticket, then drafts a reply from the summary.
class Reply < DSPyRb::Module
  def initialize
    super

    @summarize = DSPyRb::Predict["ticket -> summary"]
    @draft = DSPyRb::ChainOfThought["summary -> reply"]
  end

  def forward(ticket:)
    summary = @summarize.call(ticket:).summary
    reply = @draft.call(summary:).reply

    DSPyRb::Prediction[summary:, reply:]
  end
end

program = Reply.new

p program.named_predictors.map(&:first)
p program.instructions
