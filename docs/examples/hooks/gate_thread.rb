# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
print_account = ->(_pending) { p RequestAccount.current }

RequestAccount.with("Acme") do
  DSPyRb.context(before_call: print_account) do
    summarize.call(ticket: "Where is my order 3310?")
  end
end
