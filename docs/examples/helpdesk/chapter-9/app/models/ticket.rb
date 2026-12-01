class Ticket < ApplicationRecord
  has_many :suggested_replies, dependent: :destroy
  has_many :ledger_entries

  # After the commit, so slow model calls never hold a database transaction open.
  after_create_commit :process

  def suggest_reply
    result = DSPyRb.context(lm: model_for_next_suggestion) do
      ReplyWriter.new.call(subject:, body:)
    end

    transaction do
      suggested_reply = suggested_replies.create!(reply: result.reply, article_ids: result.article_ids)
      LedgerEntry.record!(ticket: self, work: LedgerEntry::SUGGESTED_REPLY, suggested_reply:, spend: result.spend)

      suggested_reply
    end
  end

  def ledger_total(figure)
    ledger_entries.sum(figure) unless ledger_entries.where(figure => nil).exists?
  end

  private
    def process
      result = TicketDesk.new.call(subject:, body:)

      transaction do
        update!(
          reasoning: result.reasoning,
          category: result.category,
          urgent: result.urgent,
          order_numbers: result.order_numbers,
          products: result.products
        )

        LedgerEntry.record!(ticket: self, work: LedgerEntry::TRIAGE_AND_DETAILS, spend: result.spend)
      end
    end

    def model_for_next_suggestion
      DSPyRb.lm.copy(rollout_id: SecureRandom.random_number(2**31), temperature: 1.0)
    end
end
