class Article < ApplicationRecord
  def self.search(query)
    words = query.downcase.scan(/\w{4,}/)

    matches = all.select do |article|
      article.words_in_common(words).positive?
    end

    matches.max_by(3) do |article|
      article.words_in_common(words)
    end
  end

  def words_in_common(words)
    text = "#{title} #{body}".downcase

    words.count do |word|
      text.include?(word)
    end
  end
end
