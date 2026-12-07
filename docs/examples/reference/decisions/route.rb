# frozen_string_literal: true

assess = DSPyRb::Predict[AssessTicket]
result = assess.call(ticket: "I was charged twice for my last invoice.")

case result
in { urgent: true } then puts "Page the on-call engineer"
in { team: { value: "billing" } } then puts "Send to the billing queue"
in { team: { value: "technical" } } then puts "Send to the product queue"
end
