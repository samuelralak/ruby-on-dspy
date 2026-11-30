class Ticket < ApplicationRecord
  DESK = TicketDesk.new

  # After the commit, so slow model calls never hold a database transaction open.
  after_create_commit :process

  private
    def process
      result = DESK.call(subject:, body:)

      update!(**result.to_h, **totals(result.spend))
    end

    def totals(spend)
      billed = spend.calls.reject(&:cache_hit)

      {
        model_calls: billed.size,
        tokens: billed.sum { |call| call.usage.prompt_tokens + call.usage.completion_tokens },
        cost: (billed.sum(&:cost) if billed.all?(&:cost))
      }
    end
end
