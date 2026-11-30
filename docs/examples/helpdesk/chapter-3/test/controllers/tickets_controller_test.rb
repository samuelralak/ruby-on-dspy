require "test_helper"

class TicketsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @ticket = tickets(:one)
  end

  test "should get index" do
    get tickets_url

    assert_response :success
  end

  test "should get new" do
    get new_ticket_url

    assert_response :success
  end

  test "should create ticket" do
    lm = DSPyRb::DummyLM[YAML.load_file(file_fixture("ticket_answers.yml"))]

    assert_difference("Ticket.count") do
      DSPyRb.context(lm:) do
        post tickets_url, params: { ticket: { body: @ticket.body, subject: @ticket.subject } }
      end
    end

    assert_redirected_to ticket_url(Ticket.last)

    follow_redirect!

    assert_select "div", /Category:\s+billing/
    assert_select "mark", "Urgent"
    assert_select "div", /Order numbers:\s+1234/
    assert_select "div", /Products:\s+coffee grinder/
  end

  test "should show ticket" do
    get ticket_url(@ticket)

    assert_response :success
  end

  test "should get edit" do
    get edit_ticket_url(@ticket)

    assert_response :success
  end

  test "should update ticket" do
    patch ticket_url(@ticket), params: { ticket: { body: @ticket.body, subject: @ticket.subject } }

    assert_redirected_to ticket_url(@ticket)
  end

  test "should destroy ticket" do
    assert_difference("Ticket.count", -1) do
      delete ticket_url(@ticket)
    end

    assert_redirected_to tickets_url
  end
end
