class LedgerEntry < ApplicationRecord
  NANOS_PER_DOLLAR = 1_000_000_000
  TRIAGE_AND_DETAILS = "triage and details"
  SUGGESTED_REPLY = "suggested reply"

  belongs_to :ticket
  belongs_to :suggested_reply, optional: true

  validates :work, inclusion: { in: [ TRIAGE_AND_DETAILS, SUGGESTED_REPLY ] }

  def self.record!(work:, spend:, suggested_reply: nil)
    billed = spend.calls.reject(&:cache_hit)

    create!(
      work:,
      suggested_reply:,
      billed_calls: billed.size,
      cached_calls: spend.calls.size - billed.size,
      tokens: total_tokens(billed),
      cost_nanos: total_cost_nanos(billed)
    )
  end

  def self.total_tokens(calls)
    calls.sum do |call|
      call.usage.prompt_tokens + call.usage.completion_tokens
    end
  end

  def self.total_cost_nanos(calls)
    return unless calls.all?(&:cost)

    calls.sum do |call|
      (call.cost.to_d * NANOS_PER_DOLLAR).round
    end
  end

  def readonly?
    persisted?
  end
end
