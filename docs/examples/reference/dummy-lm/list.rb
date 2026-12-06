# frozen_string_literal: true

lm = DSPyRb::DummyLM[
  [
    { category: "billing", urgent: true },
    { category: "bug", urgent: false }
  ]
]
triage = DSPyRb::Predict[TriageTicket]

DSPyRb.context(lm:) do
  p triage.call(subject: "Refund for order #1234", body: "I was charged twice for my coffee grinder.").to_h
  p triage.call(subject: "Export is broken", body: "The export button crashes the app.").to_h
end
