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

    assert_equal(
      {
        reasoning: "A double charge takes the customer's money, so it needs a reply today.",
        category: "billing",
        urgent: true,
        order_numbers: [ "1234" ],
        products: [ "coffee grinder" ]
      },
      result.to_h
    )
  end
end
