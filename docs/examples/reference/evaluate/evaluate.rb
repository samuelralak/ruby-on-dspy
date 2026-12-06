# frozen_string_literal: true

devset = [
  DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"],
  DSPyRb::Example[question: "What is the capital of Japan?", answer: "Tokyo"],
  DSPyRb::Example[question: "What is the capital of Kenya?", answer: "Nairobi"]
].map { _1.with_inputs(:question) }

exact = ->(example, prediction) { example.answer == prediction.answer }

result = DSPyRb::Evaluate[devset:, metric: exact].call(DSPyRb::Predict["question -> answer"])

puts result.score

result.results.each do |example, prediction, score|
  puts "#{example.question} #{prediction.answer}: #{score}"
end
