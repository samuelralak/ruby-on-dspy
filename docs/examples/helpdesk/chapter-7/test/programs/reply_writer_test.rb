require "test_helper"

class ReplyWriterTest < ActiveSupport::TestCase
  test "the reply writer suggests a reply with the articles it cites" do
    result = DSPyRb.context(lm: scripted_model("reply_answers.yml")) do
      ReplyWriter.new.call(
        subject: "Refund for order #1234",
        body: "I was charged twice for my coffee grinder."
      )
    end

    assert_match "refund the extra charge", result.reply
    assert_equal [ articles(:double_charge).id ], result.article_ids
  end
end
