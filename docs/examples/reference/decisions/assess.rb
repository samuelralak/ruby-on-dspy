# frozen_string_literal: true

assess = DSPyRb::Predict[AssessTicket]
result = assess.call(ticket: "Checkout fails for every customer since this morning.")

p result[:urgent]
p result[:severity]
p result[:team]
