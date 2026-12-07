# frozen_string_literal: true

Urgent = DSPyRb::Types::Noul[true => "The customer is blocked", false => "The customer has a workaround"]
Severity = DSPyRb::Types::Score["Minor", "Major", "Critical"]
Team = DSPyRb::Types::Choice["billing" => "Payments and invoices", "technical" => "Bugs and outages"]

# Decides how urgent and how bad a support ticket is, and which team owns it.
class AssessTicket < DSPyRb::Signature
  instructions "Assess a customer's support ticket for the support team."

  input :ticket, String

  output :urgent, Urgent, desc: "Is the customer blocked?"
  output :severity, Severity, desc: "How badly is the customer affected?"
  output :team, Team, desc: "Which team owns the ticket?"
end
