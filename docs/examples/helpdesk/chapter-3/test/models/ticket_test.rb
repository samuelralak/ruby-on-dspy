require "test_helper"

class TicketTest < ActiveSupport::TestCase
  test "triages a new ticket and extracts its details" do
    lm = DSPyRb::DummyLM[YAML.load_file(file_fixture("ticket_answers.yml"))]

    ticket = DSPyRb.context(lm:) do
      Ticket.create!(
        subject: "Refund for order #1234",
        body: "I was charged twice for my coffee grinder."
      )
    end

    ticket.reload

    assert_equal "billing", ticket.category
    assert ticket.urgent?
    assert_equal [ "1234" ], ticket.order_numbers
    assert_equal [ "coffee grinder" ], ticket.products
  end
end
