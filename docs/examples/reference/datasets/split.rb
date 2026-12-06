# frozen_string_literal: true

capitals = { "France" => "Paris", "Japan" => "Tokyo", "Kenya" => "Nairobi", "Peru" => "Lima" }

examples = capitals.map do |country, capital|
  DSPyRb::Example[question: "What is the capital of #{country}?", answer: capital].with_inputs(:question)
end

split = DSPyRb::DataLoader.train_test_split(examples, train_size: 0.75, random_state: 0)

p split[:train].map(&:answer)
p split[:test].map(&:answer)
