# frozen_string_literal: true

tickets = [
  ["Checkout fails for every customer since this morning.", "technical"],
  ["I can't log in, and the reset email never arrives.", "technical"],
  ["My card is declined at checkout, though it works everywhere else.", "technical"],
  ["Checkout keeps timing out for me. I got through once after several tries, but not since.", "technical"],
  ["I can't download my invoice as a PDF, and my accountant needs it by Friday.", "technical"],
  ["Please change the email on my account.", "technical"],
  ["Could you add a dark mode?", "technical"],
  ["The app crashes when I open my orders, but the website works.", "technical"],
  ["Search is slow today, but it still finds what I need.", "technical"],
  ["I was charged twice for my last invoice.", "billing"],
  ["You charged my card twice for the same order.", "billing"],
  ["I was billed for a plan I cancelled last month.", "billing"]
]

trainset = tickets.map do |ticket, team|
  DSPyRb::Example[ticket:, team:].with_inputs(:ticket)
end

right_team = ->(example, prediction) { prediction[:team].value == example.team ? 1.0 : 0.0 }

jev = DSPyRb::LM["typesafe:jev-latest"]
optimizer = DSPyRb::ReAnchor[metric: right_team]
fitted = DSPyRb.context(lm: jev) { optimizer.compile(DSPyRb::Predict[AssessTicket], trainset:) }

p optimizer.report.slice(:train_score_before, :train_score)

optimizer.report[:fitted].each do |row|
  p row.slice("field", "fold_check", "value", "skipped")
end

p fitted.fields
