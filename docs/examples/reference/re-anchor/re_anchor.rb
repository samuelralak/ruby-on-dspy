# frozen_string_literal: true

tickets = [
  ["Checkout fails for every customer since this morning.", true],
  ["I can't log in, and the reset email never arrives.", true],
  ["My card is declined at checkout, though it works everywhere else.", true],
  ["Checkout keeps timing out for me. I got through once after several tries, but not since.", true],
  ["I can't download my invoice as a PDF, and my accountant needs it by Friday.", true],
  ["Please change the email on my account.", false],
  ["Could you add a dark mode?", false],
  ["The app crashes when I open my orders, but the website works.", false],
  ["Search is slow today, but it still finds what I need.", false],
  ["I was charged twice for my last invoice.", false],
  ["You charged my card twice for the same order.", false],
  ["I was billed for a plan I cancelled last month.", false]
]

trainset = tickets.map do |ticket, urgent|
  DSPyRb::Example[ticket:, urgent:].with_inputs(:ticket)
end

scored_by_cost = lambda do |example, prediction|
  case [example.urgent, prediction.urgent?]
  in [true, false] then 0.0
  in [false, true] then 0.5
  else 1.0
  end
end

jev = DSPyRb::LM["typesafe:jev-latest"]
optimizer = DSPyRb::ReAnchor[metric: scored_by_cost]
fitted = DSPyRb.context(lm: jev) { optimizer.compile(DSPyRb::Predict[AssessTicket], trainset:) }

p optimizer.report.slice(:train_score_before, :train_score)

optimizer.report[:fitted].each do |row|
  p row.slice("field", "fold_check", "value", "skipped")
end

p fitted.fields
