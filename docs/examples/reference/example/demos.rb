# frozen_string_literal: true

france = DSPyRb::Example[question: "What is the capital of France?", answer: "Paris"]
capital = DSPyRb::Predict["question -> answer", demos: [france]]

result = capital.call(question: "What is the capital of Japan?")

result.spend.calls.first.messages[1..2].each { puts "#{_1.role}: #{_1.text}" }
