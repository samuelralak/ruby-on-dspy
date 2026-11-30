class SearchArticles < DSPyRb::Tool
  desc "Search the help center's articles. Gives each match's id, title and body."
  arg :query, String, desc: "Words for what the customer asks about"

  def call(query:)
    Article.search(query).map do |article|
      { id: article.id, title: article.title, body: article.body }
    end
  end
end
