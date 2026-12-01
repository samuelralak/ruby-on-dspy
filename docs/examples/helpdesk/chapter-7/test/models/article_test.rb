require "test_helper"

class ArticleTest < ActiveSupport::TestCase
  test "a help center search finds a word in an article's title or body" do
    assert_equal [ articles(:delivery) ], Article.mentioning("Delivery").to_a
    assert_equal [ articles(:delivery) ], Article.mentioning("parcel").to_a
  end

  test "a help center search ignores case" do
    assert_equal [ articles(:double_charge) ], Article.mentioning("REFUND").to_a
  end

  test "a help center search finds nothing when no article mentions the word" do
    assert_empty Article.mentioning("invoice")
  end
end
