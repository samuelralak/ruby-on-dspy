# frozen_string_literal: true

lm = DSPyRb::DummyLM[
  {
    "crashes" => { category: "bug", urgent: true },
    "charged twice" => { category: "billing", urgent: false }
  }
]
triage = DSPyRb::Predict[TriageTicket]

DSPyRb.context(lm:) do
  puts triage.call(subject: "Refund for order #1234", body: "I was charged twice for my coffee grinder.").category
  puts triage.call(subject: "Export is broken", body: "The export button crashes the app.").category
end
