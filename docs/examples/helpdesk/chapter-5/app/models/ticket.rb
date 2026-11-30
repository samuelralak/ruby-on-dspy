class Ticket < ApplicationRecord
  DESK = TicketDesk.new

  # After the commit, so slow model calls never hold a database transaction open.
  after_create_commit :process

  private
    def process
      self
        .then { |ticket| desk(ticket) }
        .then(&:save!)
    end

    def desk(ticket)
      result = DESK.call(subject: ticket.subject, body: ticket.body)

      ticket.tap do |t|
        t.assign_attributes(result.to_h)
      end
    end
end
