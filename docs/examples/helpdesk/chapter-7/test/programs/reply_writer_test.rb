require "test_helper"

class ReplyWriterTest < ActiveSupport::TestCase
  test "the reply writer suggests a reply from the help center" do
    result = write_reply

    assert_match "refund the extra charge", result.reply
  end

  test "the reply writer keeps only the articles its searches found" do
    result = write_reply

    assert_equal [ articles(:double_charge).id ], result.article_ids
  end

  private
    def write_reply
      DSPyRb.context(lm: scripted_model("reply_answers.yml")) do
        ReplyWriter.new.call(
          subject: "Refund for order #1234",
          body: "I was charged twice for my coffee grinder."
        )
      end
    end
end
