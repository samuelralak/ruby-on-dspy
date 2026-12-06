# frozen_string_literal: true

begin
  DSPyRb::Predict["question -> answer", instruction: "Answer in one word."]
rescue ArgumentError => e
  puts e.message
end

begin
  DSPyRb::Prediction[answer: "Paris"][:reasoning]
rescue KeyError => e
  puts e.message
end
