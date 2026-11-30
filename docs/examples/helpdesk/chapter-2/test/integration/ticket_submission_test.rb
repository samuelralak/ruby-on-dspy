require "test_helper"

class TicketSubmissionTest < ActionDispatch::IntegrationTest
  test "a customer submits a ticket and sees its category and urgency" do
    submit_ticket

    assert_select "div", /Category:\s+billing/
    assert_select "mark", "Urgent"
  end

  private
    def submit_ticket
      lm = DSPyRb::DummyLM[YAML.load_file(file_fixture("ticket_answers.yml"))]
      form = { subject: "Refund for order #1234", body: "I was charged twice for my coffee grinder." }

      DSPyRb.context(lm:) do
        post tickets_path, params: { ticket: form }
      end

      follow_redirect!
    end
end
