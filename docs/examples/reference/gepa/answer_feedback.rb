# frozen_string_literal: true

# Scores an answer against its label, with feedback when GEPA asks about one predictor.
module AnswerFeedback
  def self.call(example, prediction, _trace = nil, pred_name = nil, _pred_trace = nil)
    score = example.answer == prediction.answer ? 1.0 : 0.0

    pred_name ? DSPyRb::Prediction[score:, feedback: "The answer is #{example.answer}."] : score
  end
end
