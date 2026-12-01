require "test_helper"

class TicketTest < ActiveSupport::TestCase
  test "a new ticket arrives with a category and an urgent flag" do
    ticket = create_ticket

    assert_equal "billing", ticket.category
    assert ticket.urgent?
  end

  test "a new ticket arrives with the order numbers and products it mentions" do
    ticket = create_ticket

    assert_equal [ "1234" ], ticket.order_numbers
    assert_equal [ "coffee grinder" ], ticket.products
  end

  test "a new ticket arrives with the reasoning behind its urgency" do
    ticket = create_ticket

    assert_match "needs a reply today", ticket.reasoning
  end

  test "a new ticket's triage and details are written to its ledger" do
    entry = create_ticket.ledger_entries.sole

    assert_equal LedgerEntry::TRIAGE_AND_DETAILS, entry.work
    assert_equal 2, entry.billed_calls
    assert_nil entry.cost_nanos
    assert_equal "custom engine has no pricing provider", entry.unknown_cost_reason
  end

  test "asking for a reply saves the suggestion with its articles" do
    suggested_reply = DSPyRb.context(lm: scripted_model("reply_answers.yml")) do
      tickets(:double_charge).suggest_reply
    end

    assert_equal [ articles(:double_charge).id ], suggested_reply.reload.article_ids
  end

  test "each suggested reply for a ticket is asked for afresh" do
    ticket = tickets(:double_charge)

    first = model_options_during_next_suggestion(ticket)
    second = model_options_during_next_suggestion(ticket)

    assert_equal 1.0, first[:temperature]
    assert_equal 1.0, second[:temperature]
    assert_not_nil first[:rollout_id]
    assert_not_nil second[:rollout_id]
    assert_not_equal first[:rollout_id], second[:rollout_id]
  end

  test "a suggested reply is written to the ledger beside the reply" do
    suggested_reply = DSPyRb.context(lm: scripted_model("reply_answers.yml")) do
      tickets(:double_charge).suggest_reply
    end

    entry = LedgerEntry.find_by!(suggested_reply:)

    assert_equal LedgerEntry::SUGGESTED_REPLY, entry.work
    assert_equal 2, entry.billed_calls
  end

  test "a ticket's totals add up its ledger" do
    ticket = tickets(:late_parcel)

    assert_equal 5, ticket.ledger_total(:billed_calls)
    assert_equal 2728, ticket.ledger_total(:tokens)
    assert_equal 1_580_800, ticket.ledger_total(:cost_nanos)
  end

  test "a ticket's total cost is unknown while any of its work has no price" do
    ticket = tickets(:late_parcel)

    DSPyRb.context(lm: scripted_model("reply_answers.yml")) do
      ticket.suggest_reply
    end

    assert_nil ticket.ledger_total(:cost_nanos)
  end

  test "a deleted ticket's ledger entries stay" do
    assert_no_difference("LedgerEntry.count") do
      tickets(:late_parcel).destroy
    end
  end

  private
    def model_options_during_next_suggestion(ticket)
      options = []
      listener = ->(_call) { options << DSPyRb.lm.kwargs.slice(:rollout_id, :temperature) }

      DSPyRb.context(lm: scripted_model("reply_answers.yml"), on_call: listener) do
        ticket.suggest_reply
      end

      options.uniq.sole
    end

    def create_ticket
      ticket = DSPyRb.context(lm: scripted_model) do
        Ticket.create!(
          subject: "Refund for order #1234",
          body: "I was charged twice for my coffee grinder."
        )
      end

      ticket.reload
    end
end
