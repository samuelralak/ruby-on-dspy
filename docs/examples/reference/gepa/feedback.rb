# frozen_string_literal: true

kenya = DSPyRb::Example[question: "What is the capital of Kenya?", answer: "Nairobi"].with_inputs(:question)
wrong = DSPyRb::Prediction[answer: "Mombasa"]

p AnswerFeedback.call(kenya, wrong)
p AnswerFeedback.call(kenya, wrong, nil, "self").to_h
