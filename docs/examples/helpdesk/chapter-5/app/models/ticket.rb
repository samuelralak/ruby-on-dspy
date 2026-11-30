class Ticket < ApplicationRecord
  DESK = TicketDesk.new

  # After the commit, so slow model calls never hold a database transaction open.
  after_create_commit :process

  private
    def process
      result = DESK.call(subject:, body:)

      update!(**result.to_h)
    end
end
