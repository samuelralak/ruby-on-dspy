# frozen_string_literal: true

trainset = [
  DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"],
  DSPyRb::Example[question: "What is the capital of Japan?", answer: "Tokyo"],
  DSPyRb::Example[question: "What is the capital of Kenya?", answer: "Nairobi"]
].map { _1.with_inputs(:question) }

reflection_lm = DSPyRb::LM["openai/gpt-5", temperature: 1.0]
optimizer = DSPyRb::GEPA[metric: AnswerFeedback, auto: "light", reflection_lm:, track_stats: true]

optimizer.compile(DSPyRb::Predict["question -> answer"], trainset:)
