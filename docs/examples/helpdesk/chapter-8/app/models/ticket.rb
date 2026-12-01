class Ticket < ApplicationRecord
  has_many :suggested_replies, dependent: :destroy

  # After the commit, so slow model calls never hold a database transaction open.
  after_create_commit :process

  def suggest_reply
    result = DSPyRb.context(lm: model_for_next_suggestion) do
      ReplyWriter.new.call(subject:, body:)
    end

    suggested_replies.create!(reply: result.reply, article_ids: result.article_ids)
  end

  private
    def process
      result = TicketDesk.new.call(subject:, body:)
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

    def model_for_next_suggestion
      DSPyRb.lm.copy(rollout_id: SecureRandom.random_number(2**31), temperature: 1.0)
    end
end
