# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
print_account = ->(_pending) { p Thread.current[:account] }

Thread.current[:account] = "Acme"

account = Thread.current[:account]

set_account = lambda do |&run|
  Thread.current[:account] = account
  run.call
end

DSPyRb.context(before_call: print_account) do
  summarize.call(ticket: "Where is my order 3310?")
end

DSPyRb.context(before_call: print_account, around: set_account) do
  summarize.call(ticket: "Where is my order 3310?")
end
