# frozen_string_literal: true

# Drafts a reply to a ticket, then polishes the draft.
class ReplyWriter < DSPyRb::Module
  attr_reader :polish

  def initialize
    super

    @draft = DSPyRb::Predict["ticket -> reply"]
    @polish = DSPyRb::Predict["ticket, draft -> reply"]
  end

  def forward(ticket:)
    draft = @draft.call(ticket:)

    @polish.call(ticket:, draft: draft.reply)
  end
end
