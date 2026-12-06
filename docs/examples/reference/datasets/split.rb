# frozen_string_literal: true

tickets = [
  ["Charged twice", "I was charged twice for order 4417.", "billing", true],
  ["Return label", "How do I print a return label for order 4489?", "returns", false],
  ["Gift wrap", "Can you gift wrap order 9902?", "other", false],
  ["Can't pay", "When I press Pay, the page spins and nothing happens.", "bug", true]
]

labelled = tickets.map do |subject, body, category, urgent|
  DSPyRb::Example[subject:, body:, category:, urgent:].with_inputs(:subject, :body)
end

split = DSPyRb::DataLoader.train_test_split(labelled, train_size: 0.75, random_state: 0)

p split[:train].map(&:subject)
p split[:test].map(&:subject)
