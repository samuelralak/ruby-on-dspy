class Ticket < ApplicationRecord
  TRIAGE = DSPyRb::Predict[TriageTicket]
  DETAILS = DSPyRb::Predict[ExtractDetails]

  # After the commit, so slow model calls never hold a database transaction open.
  after_create_commit :process

  private
    def process
      self
        .then { |ticket| triage(ticket) }
        .then { |ticket| details(ticket) }
        .then(&:save!)
    end

    def triage(ticket)
      result = TRIAGE.call(subject: ticket.subject, body: ticket.body)

      ticket.tap do |t|
        t.assign_attributes(category: result.category, urgent: result.urgent)
      end
    end

    def details(ticket)
      result = DETAILS.call(subject: ticket.subject, body: ticket.body)

      ticket.tap do |t|
        t.assign_attributes(order_numbers: result.order_numbers, products: result.products)
      end
    end
end
