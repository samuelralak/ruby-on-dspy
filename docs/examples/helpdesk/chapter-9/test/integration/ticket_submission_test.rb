require "test_helper"

class TicketSubmissionTest < ActionDispatch::IntegrationTest
  test "a support agent logs a ticket and sees its category and urgency" do
    log_ticket

    assert_select "div", /Category:\s+billing/
    assert_select "mark", "Urgent"
  end

  test "a support agent sees the order numbers and products a ticket mentions" do
    log_ticket

    assert_select "div", /Order numbers:\s+1234/
    assert_select "div", /Products:\s+coffee grinder/
  end

  test "a support agent sees why a ticket was marked urgent" do
    log_ticket

    assert_select "div", /Why:\s+A double charge takes the customer's money/
  end

  test "a support agent sees what each piece of work cost and the ticket's total" do
    get ticket_path(tickets(:late_parcel))

    assert_select "tbody tr", text: /Triage and details.*\$0\.000381/m
    assert_select "tbody tr", text: /Suggested reply.*\$0\.001200/m
    assert_select "tfoot tr", text: /Total.*\$0\.001581/m
  end

  test "a support agent asks for a suggested reply and sees it with its articles" do
    ticket = tickets(:double_charge)

    get ticket_path(ticket)
    assert_select "form[action=?] button", ticket_suggested_replies_path(ticket), text: "Suggest a reply"

    DSPyRb.context(lm: scripted_model("reply_answers.yml")) do
      post ticket_suggested_replies_path(ticket)
    end

    follow_redirect!

    assert_select "p", /refund the extra charge within 5 business days/
    assert_select "p", /Based on:\s+Refunds for double charges/
  end

  test "a support agent asks for another reply and sees both" do
    ticket = tickets(:late_parcel)

    get ticket_path(ticket)
    assert_select "form[action=?] button", ticket_suggested_replies_path(ticket), text: "Suggest another reply"

    DSPyRb.context(lm: scripted_model("reply_answers.yml")) do
      post ticket_suggested_replies_path(ticket)
    end

    follow_redirect!

    assert_select "h2", text: /Suggested reply/, count: 2
  end

  test "a support agent deletes a ticket with its suggested replies" do
    assert_difference("SuggestedReply.count", -1) do
      delete ticket_path(tickets(:late_parcel))
    end

    follow_redirect!

    assert_select "p", "Ticket was successfully destroyed."
  end

  private
    def log_ticket
      form = { subject: "Refund for order #1234", body: "I was charged twice for my coffee grinder." }

      DSPyRb.context(lm: scripted_model) do
        post tickets_path, params: { ticket: form }
      end

      follow_redirect!
    end
end
