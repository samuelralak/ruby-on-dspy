# frozen_string_literal: true

result = TicketDesk.new.call(
  subject: "Wrong size",
  body: "Order 5521 came with a medium shirt, but I ordered a large."
)

p result.to_h
p result.spend.calls.size
