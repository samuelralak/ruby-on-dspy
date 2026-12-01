class LedgerEntry < ApplicationRecord
  NANOS_PER_DOLLAR = 1_000_000_000
  TRIAGE_AND_DETAILS = "triage and details"
  SUGGESTED_REPLY = "suggested reply"
  INCOMPLETE = "some calls hadn't finished or weren't recorded"

  belongs_to :ticket
  belongs_to :suggested_reply, optional: true

  validates :work, inclusion: { in: [ TRIAGE_AND_DETAILS, SUGGESTED_REPLY ] }

  def self.record!(ticket:, work:, spend:, suggested_reply: nil)
    return create!(ticket:, work:, suggested_reply:, unknown_cost_reason: INCOMPLETE) unless complete?(spend)

    billed = spend.calls.reject(&:cache_hit)

    create!(
      ticket:,
      work:,
      suggested_reply:,
      billed_calls: billed.size,
      cached_calls: spend.calls.count(&:cache_hit),
      tokens: total_tokens(billed),
      cost_nanos: total_cost_nanos(billed),
      unknown_cost_reason: reasons_for_unknown_cost(billed)
    )
  end

  def self.complete?(spend)
    spend.unrecorded.zero? && spend.running.zero?
  end

  def self.total_tokens(calls)
    calls.sum do |call|
      call.usage.prompt_tokens + call.usage.completion_tokens
    end
  end

  def self.total_cost_nanos(calls)
    return unless calls.all?(&:cost)

    dollars = calls.sum do |call|
      call.cost.to_d
    end

    (dollars * NANOS_PER_DOLLAR).round
  end

  def self.reasons_for_unknown_cost(calls)
    reasons = calls.reject(&:cost).map do |call|
      call.cost_details[:reason]
    end

    reasons.uniq.join("; ").presence
  end

  private_class_method :complete?, :total_tokens, :total_cost_nanos, :reasons_for_unknown_cost

  def readonly?
    persisted?
  end
end
