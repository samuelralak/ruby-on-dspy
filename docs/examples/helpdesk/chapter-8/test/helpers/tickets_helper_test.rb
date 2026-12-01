require "test_helper"

class TicketsHelperTest < ActionView::TestCase
  test "the button asks for a reply on a ticket with none" do
    assert_equal "Suggest a reply", suggest_reply_label(tickets(:double_charge))
  end

  test "the button asks for another reply once a ticket has one" do
    assert_equal "Suggest another reply", suggest_reply_label(tickets(:late_parcel))
  end
end
