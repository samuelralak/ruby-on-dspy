# frozen_string_literal: true

# Triages a support ticket and finds its details, in one call.
class TicketDesk < DSPyRb::Module
  def initialize
    super

    @triage = DSPyRb::ChainOfThought[TriageTicket, reasoning: :written]
    @details = DSPyRb::Predict[ExtractDetails]
  end

  def forward(subject:, body:)
    triage = @triage.call(subject:, body:)
    details = @details.call(subject:, body:)

    DSPyRb::Prediction[
      reasoning: triage.reasoning,
      category: triage.category,
      urgent: triage.urgent,
      order_numbers: details.order_numbers,
      products: details.products
    ]
  end
end
