# frozen_string_literal: true

module Support
  # Python's side of a channel's two pipes, played by the spec.
  module ChannelPeer
    PREDICTOR = {
      kind: "predict",
      fields: [
        { name: "q", role: "input" },
        { name: "a", role: "output" }
      ]
    }.freeze

    CALL = {
      predictor: PREDICTOR,
      lm: { host: "task" },
      inputs: { q: "?" }
    }.freeze

    def requests = @requests ||= IO.pipe

    def replies = @replies ||= IO.pipe

    def losses = @losses ||= Queue.new

    def channel(limit: 8)
      on_loss = ->(_) { losses << :lost }

      DSPyRb::Runtime::Channel.new(reader: replies.first, writer: requests.last, limit:, on_loss:)
    end

    def requested = JSON.parse(requests.first.gets)

    def reply(line)
      replies.last.puts(line.is_a?(String) ? line : JSON.generate(line))
      replies.last.flush
    end

    def described(id, text = "d") = { id:, kind: "described", instruction: text }

    def describing(subject, deadline: 5)
      quietly { subject.ask(DSPyRb::Wire::Describe, deadline:, predictor: PREDICTOR) }
    end

    def calling(subject, deadline: 5) = quietly { subject.ask(DSPyRb::Wire::CallRequest, deadline:, **CALL) }
  end
end
