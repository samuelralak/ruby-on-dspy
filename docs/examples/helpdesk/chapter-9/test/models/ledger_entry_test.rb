require "test_helper"

class LedgerEntryTest < ActiveSupport::TestCase
  test "a piece of work is recorded with its billed calls, tokens and cost" do
    entry = record_triage(DSPyRb::Spend.new(calls: [ priced_call, priced_call ]))

    assert_equal 2, entry.billed_calls
    assert_equal 866, entry.tokens
    assert_equal 425_600, entry.cost_nanos
  end

  test "a piece of work is recorded under the ticket it was done for" do
    entry = record_triage(DSPyRb::Spend.new(calls: [ priced_call ]))

    assert_equal tickets(:double_charge), entry.ticket
  end

  test "calls answered from DSPy's cache are recorded but not billed" do
    entry = record_triage(DSPyRb::Spend.new(calls: [ priced_call, cached_call ]))

    assert_equal 1, entry.billed_calls
    assert_equal 1, entry.cached_calls
    assert_equal 433, entry.tokens
    assert_equal 212_800, entry.cost_nanos
  end

  test "a call with no price leaves the cost unknown" do
    entry = record_triage(DSPyRb::Spend.new(calls: [ priced_call, unpriced_call ]))

    assert_nil entry.cost_nanos
  end

  test "a ticket's triage and details are recorded once" do
    spend = DSPyRb::Spend.new(calls: [ priced_call ])

    assert_raises(ActiveRecord::RecordNotUnique) do
      tickets(:late_parcel).ledger_entries.record!(work: LedgerEntry::TRIAGE_AND_DETAILS, spend:)
    end
  end

  test "a suggested reply is recorded once" do
    spend = DSPyRb::Spend.new(calls: [ priced_call ])

    assert_raises(ActiveRecord::RecordNotUnique) do
      tickets(:late_parcel).ledger_entries.record!(
        work: LedgerEntry::SUGGESTED_REPLY,
        suggested_reply: suggested_replies(:late_parcel),
        spend:
      )
    end
  end

  test "a saved ledger entry can't be updated or destroyed" do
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
      tickets(:double_charge).ledger_entries.record!(work: LedgerEntry::TRIAGE_AND_DETAILS, spend:)
    end

    def priced_call
      {
        id: SecureRandom.uuid,
        model: "openai/gpt-4.1-mini",
        messages: [],
        usage: { prompt_tokens: 400, completion_tokens: 33, cached_tokens: 0, cache_creation_tokens: 0, reasoning_tokens: 0 },
        settings: {},
        cache_hit: false,
        duration_ms: 900,
        outcome: "completed",
        cost: 0.00021279999999999997,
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
