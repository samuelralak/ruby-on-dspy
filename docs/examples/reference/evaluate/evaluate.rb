# frozen_string_literal: true

devset = [DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"].with_inputs(:question)]
exact = ->(example, prediction) { example.answer == prediction.answer }

result = DSPyRb::Evaluate[devset:, metric: exact].call(DSPyRb::Predict["question -> answer"])

puts result.score
