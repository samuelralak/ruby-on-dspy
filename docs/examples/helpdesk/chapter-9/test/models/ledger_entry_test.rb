require "test_helper"

class LedgerEntryTest < ActiveSupport::TestCase
  test "a piece of work is recorded with its billed calls, tokens and cost" do
    entry = record_triage(DSPyRb::Spend.new(calls: [ priced_call, priced_call ]))

    assert_equal 2, entry.billed_calls
    assert_equal 516, entry.tokens
    assert_equal 285_600, entry.cost_nanos
  end

  test "calls answered from DSPy's cache are recorded but not billed" do
    entry = record_triage(DSPyRb::Spend.new(calls: [ priced_call, cached_call ]))

    assert_equal 1, entry.billed_calls
    assert_equal 1, entry.cached_calls
    assert_equal 258, entry.tokens
    assert_equal 142_800, entry.cost_nanos
  end

  test "a call with no price leaves the cost unknown, with DSPy's reason" do
    entry = record_triage(DSPyRb::Spend.new(calls: [ priced_call, unpriced_call ]))

    assert_nil entry.cost_nanos
    assert_equal "no matching pricing entry", entry.unknown_cost_reason
  end

  test "calls that hadn't finished or weren't recorded leave every figure unknown" do
    entry = record_triage(DSPyRb::Spend.new(calls: [ priced_call ], running: 1))

    assert_nil entry.billed_calls
    assert_nil entry.tokens
    assert_nil entry.cost_nanos
    assert_equal "some calls hadn't finished or weren't recorded", entry.unknown_cost_reason
  end

  test "a ticket's triage and details are recorded once" do
    spend = DSPyRb::Spend.new(calls: [ priced_call ])

    assert_raises(ActiveRecord::RecordNotUnique) do
      LedgerEntry.record!(ticket: tickets(:late_parcel), work: LedgerEntry::TRIAGE_AND_DETAILS, spend:)
    end
  end

  test "a suggested reply is recorded once" do
    spend = DSPyRb::Spend.new(calls: [ priced_call ])

    assert_raises(ActiveRecord::RecordNotUnique) do
      LedgerEntry.record!(
        ticket: tickets(:late_parcel),
        work: LedgerEntry::SUGGESTED_REPLY,
        suggested_reply: suggested_replies(:late_parcel),
        spend:
      )
    end
  end

  test "a ledger entry can't be changed or deleted once written" do
    entry = ledger_entries(:late_parcel_triage)

    assert_raises(ActiveRecord::ReadOnlyRecord) do
      entry.update!(tokens: 0)
    end

    assert_raises(ActiveRecord::ReadOnlyRecord) do
      entry.destroy
    end
  end

  private
    def record_triage(spend)
      LedgerEntry.record!(ticket: tickets(:double_charge), work: LedgerEntry::TRIAGE_AND_DETAILS, spend:)
    end

    def priced_call
      {
        id: SecureRandom.uuid,
        model: "openai/gpt-4.1-mini",
        messages: [],
        usage: { prompt_tokens: 225, completion_tokens: 33, cached_tokens: 0, cache_creation_tokens: 0, reasoning_tokens: 0 },
        settings: {},
        cache_hit: false,
        duration_ms: 900,
        outcome: "completed",
        cost: 0.0001428,
        cost_details: { kind: "estimate", currency: "USD" }
      }
    end

    def cached_call
      priced_call.except(:usage).merge(cache_hit: true)
    end

    def unpriced_call
      priced_call.except(:cost).merge(cost_details: { kind: "unknown", reason: "no matching pricing entry" })
    end
end
