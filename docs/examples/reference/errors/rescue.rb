# frozen_string_literal: true

exact = ->(example, prediction) { example.answer == prediction.answer }
evaluate = DSPyRb::Evaluate[devset: [], metric: exact]

begin
  evaluate.call(DSPyRb::Predict["question -> answer"])
rescue DSPyRb::DSPyError => e
  puts e.message
  p e.python_class
  p e.retryable
end
