# frozen_string_literal: true

agent = DSPyRb::ReAct["question -> answer", tools: [OrderStatus.new], max_iters: 4]
listener = DSPyRb::StreamListener["next_thought", allow_reuse: true]
stream = DSPyRb.streamify(agent, stream_listeners: [listener])

result = stream.call(question: "Where is order 4417?") do |value|
  puts value.message if value.is_a?(DSPyRb::StatusMessage)
end

puts result.answer
