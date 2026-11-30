# frozen_string_literal: true

module Support
  # A host that runs Python, played by the spec.
  class Host
    attr_reader :requests, :attach

    def initialize(&answer)
      @requests = Queue.new
      @request_reader, request_writer = IO.pipe
      reply_reader, @reply_writer = IO.pipe

      [request_writer, reply_reader].each { _1.autoclose = false }

      @attach = "#{reply_reader.fileno},#{request_writer.fileno}"
      @thread = Support.quietly { serve(answer) }
    end

    def stop
      @reply_writer.close
    end

    # Whether Ruby ended the host's input within the seconds given.
    def ended?(seconds = 2)
      !@thread.join(seconds).nil?
    end

    private

    def serve(answer)
      while (line = @request_reader.gets)
        request = JSON.parse(line, symbolize_names: true)

        @requests << request

        Support.written(answer.call(request)).each { @reply_writer.puts(JSON.generate(_1)) }
      end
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
    Host.new { |request| Support.answer(request) }
  end

  # A host whose call asks Ruby's `lookup` first, by callback 100 more than its id, and answers with what Ruby said; a
  # call made within a callback it answers at once.
  def calling_back_host
    Host.new { |request| Support.calling_back(request) }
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

    Host.new { |request| Support.asking_next(request, asked) }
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
