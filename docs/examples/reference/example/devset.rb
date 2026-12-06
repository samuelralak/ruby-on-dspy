# frozen_string_literal: true

devset = [
  DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"],
  DSPyRb::Example[question: "What is the capital of Japan?", answer: "Tokyo"],
  DSPyRb::Example[question: "What is the capital of Kenya?", answer: "Nairobi"]
].map { _1.with_inputs(:question) }

exact = ->(example, prediction) { example.answer == prediction.answer }

p exact.call(devset.first, DSPyRb::Prediction[answer: "Paris"])
p exact.call(devset.last, DSPyRb::Prediction[answer: "Mombasa"])
