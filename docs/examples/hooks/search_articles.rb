# frozen_string_literal: true

# Searches the current account's help center for articles that mention a word.
class SearchArticles < DSPyRb::Tool
  ARTICLES = {
    "Acme" => [
      {
        id: 1,
        title: "Refunds for double charges",
        body: "If you were charged twice for one order, we refund the extra charge to your card within 5 business days."
      },
      {
        id: 2,
        title: "Delivery times",
        body: "Orders arrive in 3 to 5 business days. Track your parcel from the link in your shipping email."
      },
      {
        id: 3,
        title: "Acme's double charges",
        body: "If Acme charged you twice, we refund the extra charge the same day."
      }
    ]
  }.freeze

  desc "Search the help center for articles that mention a word. Gives each one's id, title and body."
  arg :word, String, desc: "One word the customer's question is about, such as refund"

  def call(word:)
    articles = ARTICLES.fetch(Current.account, [])

    articles.select { |article| mentions?(article, word) }.first(3)
  end

  private

  def mentions?(article, word)
    "#{article[:title]} #{article[:body]}".downcase.include?(word.downcase)
  end
end
