require "test_helper"

class TicketDeskTest < ActiveSupport::TestCase
  test "the desk runs a ticket's whole job without saving a ticket" do
    result = assert_no_difference("Ticket.count") do
      DSPyRb.context(lm: scripted_model) do
        TicketDesk.new.call(
          subject: "Refund for order #1234",
          body: "I was charged twice for my coffee grinder."
        )
      end
    end

    assert_match "needs a reply today", result.reasoning
    assert_equal "billing", result.category
    assert result.urgent
    assert_equal [ "1234" ], result.order_numbers
    assert_equal [ "coffee grinder" ], result.products
  end
end
