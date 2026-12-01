# frozen_string_literal: true

# Translated from DSPy's docs under DSPy's MIT licence, whose notice is LICENSE-DSPy at the root.

validate_answer = lambda do |example, prediction|
  example.answer.casecmp?(prediction.answer)
end

example = DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"].with_inputs(:question)

puts validate_answer.call(example, DSPyRb::Prediction[answer: "paris"])
puts validate_answer.call(example, DSPyRb::Prediction[answer: "Lyon"])
