class TriageTicket < DSPyRb::Signature
  CATEGORIES = %w[ billing shipping returns account bug other ]

  instructions "Triage a customer's support ticket for the support team."

  input :subject, String
  input :body, String

  output :category, DSPyRb::Types::Literal[*CATEGORIES]
  output :urgent, DSPyRb::Types::Boolean, desc: "Needs a reply today"
end
