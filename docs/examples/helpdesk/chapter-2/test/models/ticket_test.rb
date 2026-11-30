require "test_helper"

class TicketTest < ActiveSupport::TestCase
  test "triages a new ticket" do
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
  end
end
