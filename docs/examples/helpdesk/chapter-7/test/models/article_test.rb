require "test_helper"

class ArticleTest < ActiveSupport::TestCase
  test "a help center search finds the articles that mention its words" do
    assert_equal [ articles(:double_charge) ], Article.search("double charge refund")
  end

  test "a help center search with no matching words finds nothing" do
    assert_empty Article.search("invoice company")
  end
end
