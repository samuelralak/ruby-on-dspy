class TicketDesk < DSPyRb::Module
  def initialize
    super
    @triage = DSPyRb::ChainOfThought[TriageTicket, reasoning: :written]
    @details = DSPyRb::Predict[ExtractDetails]
  end

  def forward(subject:, body:)
    triage = @triage.call(subject:, body:)
    details = @details.call(subject:, body:)

    DSPyRb::Prediction[**triage.to_h, **details.to_h]
  end
end
