class Ticket < ApplicationRecord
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
      # Written reasoning explains the triage on any model; DSPy's own may be a plan, or empty.
      result = DSPyRb::ChainOfThought[TriageTicket, reasoning: :written].call(subject: ticket.subject, body: ticket.body)

      ticket.tap do |t|
        t.assign_attributes(
          reasoning: result.reasoning,
          category: result.category,
          urgent: result.urgent
        )
      end
    end

    def details(ticket)
      result = DSPyRb::Predict[ExtractDetails].call(subject: ticket.subject, body: ticket.body)

      ticket.tap do |t|
        t.assign_attributes(order_numbers: result.order_numbers, products: result.products)
      end
    end
end
