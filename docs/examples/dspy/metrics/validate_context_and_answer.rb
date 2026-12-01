# frozen_string_literal: true

# Translated from DSPy's docs under DSPy's MIT licence, whose notice is LICENSE-DSPy at the root.

validate_context_and_answer = lambda do |example, prediction|
  answer_match = example.answer.casecmp?(prediction.answer)
  context_match = prediction.context.any? { |passage| passage.include?(prediction.answer.downcase) }

  [answer_match, context_match].count(true) / 2.0
end

example = DSPyRb::Example[question: "What gas do plants take in?", answer: "carbon dioxide"].with_inputs(:question)
context = ["Plants take in carbon dioxide and give off oxygen."]

puts validate_context_and_answer.call(example, DSPyRb::Prediction[answer: "Carbon dioxide", context:])
puts validate_context_and_answer.call(example, DSPyRb::Prediction[answer: "oxygen", context:])
