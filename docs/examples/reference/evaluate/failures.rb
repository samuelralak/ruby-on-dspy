# frozen_string_literal: true

devset = [
  DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"],
  DSPyRb::Example[question: "What is the capital of Japan?", answer: "Tokyo"],
  DSPyRb::Example[question: "What is the capital of Kenya?", answer: "Nairobi"]
].map { _1.with_inputs(:question) }

exact = ->(example, prediction) { example.answer == prediction.answer }
program = DSPyRb::Predict["question -> answer"]

result = DSPyRb::Evaluate[devset:, metric: exact].call(program)
_example, prediction, score = result.results.last

puts result.score
p prediction.to_h
p score

begin
  DSPyRb::Evaluate[devset:, metric: exact, max_errors: 1].call(program)
rescue DSPyRb::DSPyError => e
  puts e.message
end
