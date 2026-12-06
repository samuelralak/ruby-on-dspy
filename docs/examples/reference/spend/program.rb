# frozen_string_literal: true

# Sums up a support ticket, then drafts a reply from the summary.
class TicketReply < DSPyRb::Module
  def initialize
    super

    @summarize = DSPyRb::Predict["ticket -> summary"]
    @draft = DSPyRb::ChainOfThought["summary -> reply"]
  end

  def forward(ticket:)
    summary = @summarize.call(ticket:).summary

    @draft.call(summary:)
  end
end

result = TicketReply.new.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")

p result.spend.calls.map(&:component)
