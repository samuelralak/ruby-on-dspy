# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
print_account = ->(_pending) { p RequestAccount.current }

RequestAccount.with("Acme") do
  account = RequestAccount.current
  set_account = ->(&run) { RequestAccount.with(account, &run) }

  DSPyRb.context(before_call: print_account, around: set_account) do
    summarize.call(ticket: "Where is my order 3310?")
  end
end
