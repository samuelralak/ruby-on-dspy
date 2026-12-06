# frozen_string_literal: true

trainset = [
  DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"],
  DSPyRb::Example[question: "What is the capital of Japan?", answer: "Tokyo"],
  DSPyRb::Example[question: "What is the capital of Kenya?", answer: "Nairobi"]
].map { _1.with_inputs(:question) }

exact = ->(example, prediction, _trace = nil) { example.answer == prediction.answer }

optimizer = DSPyRb::MIPROv2[metric: exact, auto: "light"]
compiled = optimizer.compile(DSPyRb::Predict["question -> answer"], trainset:)

puts compiled.instruction
p compiled.demos
