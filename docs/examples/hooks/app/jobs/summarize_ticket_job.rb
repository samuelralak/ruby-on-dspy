class SummarizeTicketJob < ApplicationJob
  def perform(ticket)
    DSPyRb::Predict["ticket -> summary"].call(ticket:).summary
  end
end
