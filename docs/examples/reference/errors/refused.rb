# frozen_string_literal: true

exact = ->(example, prediction) { example.answer == prediction.answer }

begin
  DSPyRb::Evaluate[devset: [], metric: exact, num_thread: 4]
rescue DSPyRb::Error => e
  puts e.message
end
