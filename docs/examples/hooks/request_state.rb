# frozen_string_literal: true

account = Account.find_by!(name: "Acme")
set_account = ->(&run) { Current.set(account:, &run) }

result = Current.set(account:) do
  DSPyRb.context(around: set_account) do
    ReplyWriter.new.call(subject: "Charged twice", body: "I was charged twice for order 4417.")
  end
end

turn = result.history["messages"].first
search = turn.dig("tool_calls", "tool_call_results", "tool_call_results").first

search["value"].each do |article|
  puts article["title"]
end
