# frozen_string_literal: true

exact = ->(example, prediction) { example.answer == prediction.answer }
example = DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"].with_inputs(:question)

p exact.call(example, DSPyRb::Prediction[answer: "Paris"])
p exact.call(example, DSPyRb::Prediction[answer: "Lyon"])
