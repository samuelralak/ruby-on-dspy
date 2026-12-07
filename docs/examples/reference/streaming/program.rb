# frozen_string_literal: true

writer = ReplyWriter.new
listener = DSPyRb::StreamListener["reply", predict: writer.polish, predict_name: "polish"]
stream = DSPyRb.streamify(writer, stream_listeners: [listener])
streamed_by = []

stream.call(ticket: "I was charged twice for order 4521.") do |value|
  streamed_by << value.predict_name
  print value.chunk
end

puts
p streamed_by.uniq
