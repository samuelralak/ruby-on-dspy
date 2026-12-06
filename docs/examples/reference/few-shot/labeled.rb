# frozen_string_literal: true

trainset = [
  DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"],
  DSPyRb::Example[question: "What is the capital of Japan?", answer: "Tokyo"],
  DSPyRb::Example[question: "What is the capital of Kenya?", answer: "Nairobi"]
].map { _1.with_inputs(:question) }

program = DSPyRb::Predict["question -> answer"]
compiled = DSPyRb::LabeledFewShot[k: 2].compile(program, trainset:)

p program.demos
p compiled.demos.map(&:answer)
p compiled.compiled?
