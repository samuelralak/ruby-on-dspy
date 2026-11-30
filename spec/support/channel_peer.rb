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

    # Each example's pipes end with it, so no thread it left writing to Python or reading from it outlives it.
    def self.included(group)
      group.after { [@requests&.first, @replies&.last].compact.each(&:close) }
    end

    def requests
      @requests ||= IO.pipe
    end

    def replies
      @replies ||= IO.pipe
    end

    def losses
      @losses ||= Queue.new
    end

    def channel(limit: 8, window: 5)
      on_loss = ->(_) { losses << :lost }

      DSPyRb::Runtime::Channel.new(replies: replies.first, requests: requests.last, limit:, on_loss:, window:)
    end

    # Ruby's next line, or a failure once the seconds pass without one.
    def requested(seconds = 3)
      JSON.parse(Support.line(requests.first, seconds))
    end

    # What reaches the request pipe within the time given, up to the end of a line.
    def drained(seconds)
      text = +""
      ends = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds

      until text.end_with?("\n") || Process.clock_gettime(Process::CLOCK_MONOTONIC) > ends
        chunk = requests.first.read_nonblock(65_536, exception: false)

        chunk.is_a?(String) ? text << chunk : requests.first.wait_readable(0.05)
      end

      text
    end

    def reply(line)
      replies.last.puts(line.is_a?(String) ? line : JSON.generate(line))
      replies.last.flush
    end

    def described(id, text = "d")
      { id:, kind: "described", instruction: text }
    end

    # Python's alive line, which names no request.
    def alive
      reply(kind: "alive")
    end

    def progress(id, **call)
      { id:, kind: "progress", call: Support.model_call({}).merge(call) }
    end

    def tool(id, request, **args)
      { id:, kind: "tool", request:, tool: "lookup", args: }
    end

    def describing(subject)
      quietly { replied(subject.ask(DSPyRb::Wire::Describe, predictor: PREDICTOR)) }
    end

    def calling(subject, **)
      quietly { replied(subject.ask(DSPyRb::Wire::CallRequest, **CALL, **)) }
    end

    # An exchange's reply, or the error of an end that is none: a loss, or a reply that breaks the wire.
    def replied(exchange)
      exchange.reply.is_a?(DSPyRb::Wire::Shape) ? exchange.reply : raise(exchange.error)
    end

    # A call whose callbacks `serve` answers, asked on a thread of its own.
    def serving(subject, serve)
      quietly { subject.ask(DSPyRb::Wire::CallRequest, serve:, **CALL) }
    end

    # A call whose callback, after one model call, makes a call of its own: the thread asking it, its id, and the
    # inner request's id.
    def nesting(subject)
      serve = ->(callback, _) { { value: callback.ask(DSPyRb::Wire::CallRequest, **CALL).id } }
      asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, serve:, **CALL) }
      outer = requested["id"]

      reply(progress(outer, model: "program"))
      reply(tool(1, outer))

      [asking, outer, requested["id"]]
    end

    # A call whose callback makes a call of its own, whose model calls `report` takes: the thread asking the outer call,
    # and its id.
    def reporting_within(subject, report)
      serve = ->(callback, _) { { value: callback.ask(DSPyRb::Wire::CallRequest, report:, **CALL).id } }
      asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, serve:, **CALL) }

      [asking, requested["id"]]
    end

    # Python's lines for a nested request: one model call, then its reply with the counts given.
    def judged(nested, **counts)
      reply(progress(nested, model: "judge"))
      reply(id: nested, kind: "completed", outputs: {}, **counts)
    end

    # What a fresh channel's first request, 1, raises for Python's line: the Fault it names, or the loss.
    def met(line)
      asking = describing(channel(window: 30))

      requested
      reply(line)
      asking.join(3)
    rescue DSPyRb::Error => e
      [e.class, e.message]
    end

    # What Ruby answered a callback whose code is `serve`, the thread asking its request, and that request's id.
    def answered(serve)
      subject = channel
      asking = serving(subject, serve)
      id = requested["id"]

      reply(tool(1, id))

      [requested["error"], asking, id]
    end
  end
end
