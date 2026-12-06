# frozen_string_literal: true

tickets = [
  ["Charged twice", "I was charged twice for order 4417.", "billing", true],
  ["Return label", "How do I print a return label for order 4489?", "returns", false],
  ["Gift wrap", "Can you gift wrap order 9902?", "other", false]
]

trainset = tickets.map do |subject, body, category, urgent|
  DSPyRb::Example[subject:, body:, category:, urgent:].with_inputs(:subject, :body)
end

triage_right = lambda do |example, prediction, _trace = nil|
  example.category == prediction.category && example.urgent == prediction.urgent
end

optimizer = DSPyRb::BootstrapFewShot[metric: triage_right, max_bootstrapped_demos: 2, max_labeled_demos: 2]
compiled = optimizer.compile(DSPyRb::Predict[TriageTicket], trainset:)

puts compiled.demos.map(&:to_h)
p compiled.compiled?
