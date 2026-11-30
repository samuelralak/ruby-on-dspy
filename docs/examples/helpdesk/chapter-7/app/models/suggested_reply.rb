class SuggestedReply < ApplicationRecord
  belongs_to :ticket

  def articles
    Article.where(id: article_ids)
  end
end
