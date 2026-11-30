# frozen_string_literal: true

module Support
  # A Python the spec plays over two pipes, which the gem greets and asks as it would a spawned one.
  class Host
    extend Dry::Initializer

    # The LM the specs name on a played Python, which never builds it.
    TASK = DSPyRb::LM["openai/task"]

    param :answer, reader: :private
    option :requests, default: proc { Queue.new }

    # Ruby writes requests to the last end of the first pipe, and reads replies from the first end of the second.
    option :request_pipe, default: proc { IO.pipe(Encoding::UTF_8) }, reader: :private
    option :reply_pipe, default: proc { IO.pipe(Encoding::UTF_8) }, reader: :private

    option :thread, default: proc { Support.quietly { serve } }, reader: :private

    # The Python the gem starts in place of a spawned one, greeted over the pipes.
    def python
      channel = DSPyRb::Runtime::Channel.new(
        replies: reply_pipe.first,
        requests: request_pipe.last,
        limit: DSPyRb.config.threads
      )

      DSPyRb::Runtime::Python.new(channel, channel.ask(DSPyRb::Wire::Hello, protocol: DSPyRb::Wire::PROTOCOL).reply)
    end

    # Ruby's two ends by number, as an attachment takes them, which then owns them.
    def attach
      [reply_pipe.first, request_pipe.last].each { _1.autoclose = false }

      "#{reply_pipe.first.fileno},#{request_pipe.last.fileno}"
    end

    def stop
      reply_pipe.last.close
    end

    # Whether Ruby ended the host's input within the seconds given.
    def ended?(seconds = 2)
      !thread.join(seconds).nil?
    end

    private

    # Until Ruby's requests end, as a spawned Python's do; its replies end with them.
    def serve
      while (line = request_pipe.first.gets)
        request = JSON.parse(line, symbolize_names: true)

        requests << request
        reply(answer.call(request))
      end
    ensure
      reply_pipe.last.close
    end

    def reply(answered)
      Support.written(answered).each { reply_pipe.last.puts(JSON.generate(_1)) }
    end
  end

  # How Python answers a request whose callback Ruby answered as fatal.
  RUBY_ABORT = { ancestry: %w[RubyAbort BaseException], message: "m", retryable: false }.freeze

  module_function

  # Python's lines for a reply: each of its model calls as progress, then the reply itself; several lines as they are.
  def written(reply)
    return [] unless reply
    return reply if reply.is_a?(::Array)

    calls = reply.fetch(:calls, [])

    [*calls.map { { id: reply[:id], kind: "progress", call: _1 } }, reply.except(:calls)]
  end

  # A host that answers every request, each output field "ok", and records what it was asked.
  def completing_host
    Host.new(->(request) { Support.answer(request) })
  end

  # A host whose call asks Ruby's `lookup` first, by callback 100 more than its id, and answers with what Ruby said; a
  # call made within a callback it answers at once.
  def calling_back_host
    Host.new(->(request) { Support.calling_back(request) })
  end

  def calling_back(request)
    id = request[:id]

    case request[:kind]
    when "returned" then { id: id - 100, kind: "completed", outputs: { answer: request[:value].to_s } }
    when "raised" then { id: id - 100, kind: "failed", error: RUBY_ABORT }
    when "call" then request[:within] ? answer(request) : asking(id)
    else answer(request)
    end
  end

  def asking(request)
    { id: request + 100, kind: "tool", request:, tool: "lookup", args: {} }
  end

  # A host whose call or direct call asks Ruby for its DummyLM's next answer, by callback 100 more than its id, a
  # ReAct's then Ruby's `lookup`, by 200 more, and replies with what Ruby gave; for fewer than 100 requests.
  def next_asking_host
    asked = {}

    Host.new(->(request) { Support.asking_next(request, asked) })
  end

  def asking_next(request, asked)
    id = request[:id] % 100

    case request[:kind]
    when "call", "generate" then (asked[id] = { request:, given: [] }) && { id: id + 100, kind: "next", request: id }
    when "returned" then given_next(asked.fetch(id), request[:value])
    when "raised" then { id:, kind: "failed", error: RUBY_ABORT }
    else answer(request)
    end
  end

  # A ReAct's tool callback after its next, else the reply, with what Ruby gave so far.
  def given_next(asked, value)
    request = asked[:request]
    id = request[:id]
    given = asked[:given] << value
    calls = [model_call(request)]

    return { id: id + 200, kind: "tool", request: id, tool: "lookup", args: {} } if given.one? && react?(request)
    return { id:, kind: "generated", outputs: [given.join(", ")], calls: } if request[:kind] == "generate"

    { id:, kind: "completed", outputs: { answer: given.join(", ") }, calls: }
  end

  def react?(request)
    request.dig(:predictor, :kind) == "react"
  end

  def answer(request)
    id = request[:id]

    case request[:kind]
    when "hello" then welcome(id)
    when "describe" then { id:, kind: "described", instruction: "Described by the host." }
    when "measure" then { id:, kind: "measured", score: { prediction: { score: 0.5 } }, calls: [model_call(request)] }
    when "generate" then { id:, kind: "generated", outputs: ["ok", { text: "ok" }], calls: [model_call(request)] }
    else { id:, kind: "completed", outputs: outputs_for(request[:predictor]), calls: [model_call(request)] }
    end
  end

  def outputs_for(predictor)
    outputs = predictor[:fields].select { _1[:role] == "output" }.to_h { [_1[:name].to_sym, "ok"] }

    predictor[:kind] == "chain_of_thought" ? { reasoning: "ok", **outputs } : outputs
  end

  def model_call(request)
    {
      component: request[:component],
      instruction: instruction_of(request),
      model: "task",
      messages: [],
      settings: {},
      cache_hit: false,
      duration_ms: 1,
      outcome: "completed"
    }.compact
  end

  # The text a call's predictor holds; none for a direct call, which no predictor makes.
  def instruction_of(request)
    request.dig(:predictor, :instructions) || "Described by the host." unless request[:kind] == "generate"
  end

  def calls_asked(host)
    host.requests.size.times.map { host.requests.pop }.select { _1[:kind] == "call" }
  end

  def welcome(id, **changes)
    {
      id:,
      kind: "welcome",
      protocol: DSPyRb::Wire::PROTOCOL,
      package: DSPyRb::VERSION,
      dspy: DSPyRb::DSPY_VERSION,
      python: "#{DSPyRb::PYTHON_VERSION}.12",
      host: { lms: ["task"], threads: 2 }
    }.merge(changes)
  end
end
