# frozen_string_literal: true

tickets = [
  ["Checkout fails for every customer.", true],
  ["I can't log in, and the reset email never arrives.", true],
  ["Please change the email on my account.", false],
  ["Could you add a dark mode?", false]
]

trainset = tickets.map do |ticket, urgent|
  DSPyRb::Example[ticket:, urgent:].with_inputs(:ticket)
end

urgent_right = ->(example, prediction) { prediction.urgent? == example.urgent }

optimizer = DSPyRb::ReAnchor[metric: urgent_right, require_cache: false]
fitted = optimizer.compile(DSPyRb::Predict[AssessTicket], trainset:)

p optimizer.report.slice(:train_score_before, :train_score)

optimizer.report[:fitted].each do |row|
  p row.slice("field", "value", "skipped")
end

p fitted.fields
