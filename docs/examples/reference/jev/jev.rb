# frozen_string_literal: true

jev = DSPyRb::LM["typesafe:jev-latest"]
assess = DSPyRb::Predict[AssessTicket]

result = DSPyRb.context(lm: jev) do
  assess.call(ticket: "Checkout fails for every customer since this morning.")
end

p result[:urgent]
p result[:severity]
p result[:team]
