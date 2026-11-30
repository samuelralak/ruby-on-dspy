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
        t.assign_attributes(spent(result.spend))
      end
    end

    def spent(spend)
      billed = spend.calls.reject(&:cache_hit)
      costs = billed.map(&:cost)

      {
        model_calls: spend.calls.size,
        tokens: billed.sum { |call| call.usage.prompt_tokens + call.usage.completion_tokens },
        cost: (costs.sum unless costs.include?(nil))
      }
    end
end
