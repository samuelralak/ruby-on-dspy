require "test_helper"

class SearchArticlesTest < ActiveSupport::TestCase
  test "the search tool gives each matching article's id, title and body" do
    article = articles(:delivery)

    assert_equal [ { "id" => article.id, "title" => article.title, "body" => article.body } ],
                 SearchArticles.new.call(word: "parcel")
  end
end
