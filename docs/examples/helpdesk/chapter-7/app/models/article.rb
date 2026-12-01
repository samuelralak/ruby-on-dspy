class Article < ApplicationRecord
  def self.mentioning(word)
    pattern = "%#{sanitize_sql_like(word)}%"

    where("title LIKE :pattern OR body LIKE :pattern", pattern:)
  end
end
