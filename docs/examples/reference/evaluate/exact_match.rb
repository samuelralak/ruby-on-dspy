# frozen_string_literal: true

example = DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"].with_inputs(:question)
exact_match = DSPyRb::Metric.answer_exact_match

p exact_match.call(example, DSPyRb::Prediction[answer: "paris."])
p exact_match.call(example, DSPyRb::Prediction[answer: "Lyon"])
