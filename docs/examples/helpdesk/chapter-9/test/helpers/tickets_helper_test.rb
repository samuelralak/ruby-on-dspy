require "test_helper"

class TicketsHelperTest < ActionView::TestCase
  test "the button asks for a reply on a ticket with none" do
    assert_equal "Suggest a reply", suggest_reply_label(tickets(:double_charge))
  end

  test "the button asks for another reply once a ticket has one" do
    assert_equal "Suggest another reply", suggest_reply_label(tickets(:late_parcel))
  end

  test "a cost shows in dollars to six places" do
    assert_equal "$0.001581", dollars(1_580_800)
  end

  test "an unknown cost shows as unknown" do
    assert_equal "unknown", dollars(nil)
  end
end
