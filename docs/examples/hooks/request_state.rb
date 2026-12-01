# frozen_string_literal: true

result = Current.with_account("Acme") do
  account = Current.account
  set_account = ->(&run) { Current.with_account(account, &run) }

  DSPyRb.context(around: set_account) do
    ReplyWriter.new.call(subject: "Charged twice", body: "I was charged twice for order 4417.")
  end
end

turn = result.history["messages"].first
search = turn.dig("tool_calls", "tool_call_results", "tool_call_results").first

search["value"].each do |article|
  puts article["title"]
end
