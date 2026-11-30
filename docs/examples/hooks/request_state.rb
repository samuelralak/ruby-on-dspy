# frozen_string_literal: true

agent = DSPyRb::ReAct["question -> answer", tools: [OrderStatus.new], max_iters: 3]

# What the agent's first tool call gave back, read from its history.
def first_result(result)
  result.history["messages"].first.dig("tool_calls", "tool_call_results", "tool_call_results").first["value"]
end

Current.with_account("acme") do
  account = Current.account

  DSPyRb.context(around: ->(&run) { Current.with_account(account, &run) }) do
    puts first_result(agent.call(question: "Where is order 8817?"))
  end
end
