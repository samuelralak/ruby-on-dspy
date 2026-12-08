# frozen_string_literal: true

subject_line = DSPyRb::Predict["ticket -> subject_line", config: { n: 3 }]
result = subject_line.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")

p result.completions.map(&:subject_line)
puts result.subject_line
