class Ticket < ApplicationRecord
  TRIAGE = DSPyRb::Predict[TriageTicket]

  # After the commit, so a slow model call never holds a database transaction open.
  after_create_commit :process

  private
    def process
      self
        .then { |ticket| triage(ticket) }
        .then(&:save!)
    end

    def triage(ticket)
      result = TRIAGE.call(subject: ticket.subject, body: ticket.body)

      ticket.tap do |t|
        t.assign_attributes(category: result.category, urgent: result.urgent)
      end
    end
end
