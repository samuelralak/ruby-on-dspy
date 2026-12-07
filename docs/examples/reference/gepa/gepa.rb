# frozen_string_literal: true

trainset = [
  DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"],
  DSPyRb::Example[question: "What is the capital of Japan?", answer: "Tokyo"],
  DSPyRb::Example[question: "What is the capital of Kenya?", answer: "Nairobi"]
].map { _1.with_inputs(:question) }

reflection_lm = DSPyRb::LM["openai/gpt-5", temperature: 1.0]
optimizer = DSPyRb::GEPA[
  metric: AnswerFeedback,
  auto: "light",
  reflection_lm:,
  track_stats: true,
  track_best_outputs: true
]
compiled = optimizer.compile(DSPyRb::Predict["question -> answer"], trainset:)

puts compiled.instruction
p compiled.detailed_results[:val_aggregate_scores]

kenya = compiled.detailed_results[:best_outputs_valset]["2"]

kenya.each { |index, prediction| p [index, prediction.answer] }
