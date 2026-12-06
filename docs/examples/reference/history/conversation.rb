# frozen_string_literal: true

reply = DSPyRb::Predict[Reply]
history = DSPyRb::History[messages: []]

["Where is my order 3310?", "Which day will it arrive?"].each do |message|
  result = reply.call(message:, history:)
  history = DSPyRb::History[messages: [*history.messages, { message:, reply: result.reply }]]

  p result.spend.calls.first.messages.map(&:role)
end
