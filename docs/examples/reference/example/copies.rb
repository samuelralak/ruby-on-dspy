# frozen_string_literal: true

example = DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"].with_inputs(:question)

japan = example.copy(question: "What is the capital of Japan?", answer: "Tokyo")
unanswered = example.without(:answer)

p japan.to_h
p japan.inputs.to_h
p unanswered.to_h
