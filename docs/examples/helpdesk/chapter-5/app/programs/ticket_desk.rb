class TicketDesk < DSPyRb::Module
  def initialize
    super

    @triage = DSPyRb::ChainOfThought[TriageTicket, reasoning: :written]
    @details = DSPyRb::Predict[ExtractDetails]
  end

  def forward(subject:, body:)
    DSPyRb::Prediction[
      **@triage.call(subject:, body:).to_h,
      **@details.call(subject:, body:).to_h
    ]
  end
end
