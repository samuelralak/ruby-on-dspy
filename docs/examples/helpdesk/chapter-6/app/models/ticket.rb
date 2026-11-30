class Ticket < ApplicationRecord
  DESK = TicketDesk.new

  # After the commit, so slow model calls never hold a database transaction open.
  after_create_commit :process

  private
    def process
      result = DESK.call(subject:, body:)
      billed = result.spend.calls.reject(&:cache_hit)

      update!(
        reasoning: result.reasoning,
        category: result.category,
        urgent: result.urgent,
        order_numbers: result.order_numbers,
        products: result.products,
        model_calls: billed.size,
        tokens: total_tokens(billed),
        cost: total_cost(billed)
      )
    end

    def total_tokens(calls)
      calls.sum do |call|
        call.usage.prompt_tokens + call.usage.completion_tokens
      end
    end

    def total_cost(calls)
      calls.sum(&:cost) if calls.all?(&:cost)
    end
end
