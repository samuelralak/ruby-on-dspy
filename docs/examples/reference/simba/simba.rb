# frozen_string_literal: true

trainset = [
  DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"],
  DSPyRb::Example[question: "What is the capital of Japan?", answer: "Tokyo"],
  DSPyRb::Example[question: "What is the capital of Kenya?", answer: "Nairobi"]
].map { _1.with_inputs(:question) }

exact = ->(example, prediction) { prediction&.answer == example.answer }

optimizer = DSPyRb::SIMBA[metric: exact, bsize: 3]
compiled = optimizer.compile(DSPyRb::Predict["question -> answer"], trainset:)

puts compiled.instruction
p compiled.demos
