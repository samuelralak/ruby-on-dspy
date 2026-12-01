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

  test "a new ticket records its model calls, tokens and cost" do
    ticket = create_ticket

    assert_equal 2, ticket.model_calls
    assert_equal 0, ticket.tokens
    assert_nil ticket.cost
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
