# frozen_string_literal: true

# Summarizes a support ticket.
class SummarizeTicketJob < ApplicationJob
  def perform(ticket)
    DSPyRb::Predict["ticket -> summary"].call(ticket:).summary
  end
end
