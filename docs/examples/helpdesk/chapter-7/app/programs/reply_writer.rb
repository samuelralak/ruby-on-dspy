class ReplyWriter < DSPyRb::Module
  def initialize
    super

    @agent = DSPyRb::ReAct[SuggestReply, tools: [ SearchArticles.new ], max_iters: 5]
  end

  def forward(subject:, body:)
    @agent.call(subject:, body:)
  end
end
