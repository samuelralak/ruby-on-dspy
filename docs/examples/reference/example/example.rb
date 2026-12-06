# frozen_string_literal: true

example = DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"].with_inputs(:question)

p example.inputs.to_h
p example.labels.to_h
p example.answer
