# frozen_string_literal: true

# Searches the current account's help center for articles that mention a word.
class SearchArticles < DSPyRb::Tool
  desc "Search the help center for articles that mention a word. Gives each one's id, title and body."
  arg :word, String, desc: "One word the customer's question is about, such as refund"

  def call(word:)
    puts "Searching #{Current.account.name}'s articles for #{word}"

    Current.account.articles.mentioning(word).limit(3).as_json(only: %i[id title body])
  end
end
