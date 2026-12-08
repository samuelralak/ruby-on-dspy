# frozen_string_literal: true

Urgent = DSPyRb::Types::Noul[true => "The customer is blocked", false => "The customer has a workaround"]
Severity = DSPyRb::Types::Score[
  "A small annoyance, and everything still works",
  "Part of the shop fails, and there's a way around it",
  "The customer can't buy or get into their account"
]
Team = DSPyRb::Types::Choice["billing" => "Payments and invoices", "technical" => "Bugs and outages"]

# Decides how urgent and how bad a support ticket is, and which team owns it.
class AssessTicket < DSPyRb::Signature
  instructions "A customer's support ticket."

  input :ticket, String, desc: "The ticket, as the customer wrote it"

  output :urgent, Urgent, desc: "Is the customer blocked?"
  output :severity, Severity, desc: "How badly is the customer affected?"
  output :team, Team, desc: "Which team owns the ticket?"
end
