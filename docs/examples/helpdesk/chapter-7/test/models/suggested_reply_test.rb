require "test_helper"

class SuggestedReplyTest < ActiveSupport::TestCase
  test "a suggested reply lists the articles it is based on" do
    assert_equal [ articles(:delivery) ], suggested_replies(:late_parcel).articles
  end
end
