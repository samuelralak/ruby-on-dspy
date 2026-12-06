# frozen_string_literal: true

demo = DSPyRb::Example[ticket: "Order 3318 was due on Monday and hasn't arrived.", summary: "Order 3318 is late."]
summarize = DSPyRb::Predict["ticket -> summary", demos: [demo]]
result = summarize.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")
_system, demo_ticket, demo_summary = result.spend.calls.first.messages

puts demo_ticket.text
puts demo_summary.text
