class ReplyWriter < DSPyRb::Module
  def initialize
    super

    @agent = DSPyRb::ReAct[SuggestReply, tools: [ SearchArticles.new ], max_iters: 5]
  end

  def forward(subject:, body:)
    result = @agent.call(subject:, body:)

    DSPyRb::Prediction[reply: result.reply, article_ids: cited_and_found(result)]
  end

  private
    def cited_and_found(result)
      result.article_ids & found_article_ids(result.history)
    end

    def found_article_ids(history)
      searches(history).flat_map do |search|
        search["value"].pluck("id")
      end
    end

    def searches(history)
      results = history["messages"].flat_map do |turn|
        turn.dig("tool_calls", "tool_call_results", "tool_call_results")
      end

      results.select do |result|
        result["name"] == SearchArticles.tool_name && !result["is_error"]
      end
    end
end
