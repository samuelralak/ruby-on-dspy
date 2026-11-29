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

  # How DSPy's Evaluate fails for an empty devset.
  EMPTY = { ancestry: %w[ValueError Exception BaseException], message: "devset is empty", retryable: false }.freeze

  # The outputs a host's evaluate gives for every example, and the row a built-in metric scores for each.
  OK = { answer: "ok" }.freeze
  ROW = { prediction: OK, score: { value: true } }.freeze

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

  # A host whose evaluate makes one model call, then asks Ruby's metric about every example at once, each prediction's
  # answer "ok", and answers with the scores Ruby gave; a call made within a metric it answers at once.
  def evaluating_host
    answers = {}

    Host.new { |request| Support.evaluating(request, answers) }
  end

  def evaluating(request, answers)
    case request[:kind]
    when "evaluate" then asking_metric(request, answers)
    when "returned", "raised" then scored(request, answers)
    else answer(request)
    end
  end

  def asking_metric(request, answers)
    id = request[:id]

    return { id:, kind: "failed", error: EMPTY } if request[:devset].empty?
    return { id:, kind: "evaluated", score: 100.0, rows: request[:devset].map { ROW } } if request.dig(:metric, :name)

    answers[:evaluate] = request

    asked = request[:devset].each_with_index.map do |example, index|
      { id: 101 + index, kind: "metric", request: id, example:, prediction: OK }
    end

    [{ id:, kind: "progress", call: model_call(request) }, *asked]
  end

  # Once every example is scored: each score as Ruby gave it, a raised one failing its row, summed as DSPy sums them.
  def scored(answer, answers)
    answers[answer[:id]] = answer
    evaluate = answers[:evaluate]
    rows = evaluate[:devset].each_index.map { answers[101 + _1] }

    return if rows.include?(nil)

    rows = rows.map { row(_1) }

    { id: evaluate[:id], kind: "evaluated", score: percentage(rows), rows: }
  end

  def row(answer)
    return { prediction: {}, score: { value: 0 } } if answer[:kind] == "raised"

    { prediction: OK, score: answer.slice(:value, :prediction) }
  end

  def percentage(rows)
    (100 * rows.sum { points(_1[:score]) }.to_f / rows.size).round(2)
  end

  # A score as a number: Python counts true as 1, and a prediction by its score.
  def points(score)
    { true => 1, false => 0 }.fetch(score.fetch(:value) { score[:prediction][:score] }) { _1 }
  end

  def answer(request)
    id = request[:id]

    case request[:kind]
    when "hello" then welcome(id)
    when "describe" then { id:, kind: "described", instruction: "Described by the host." }
    when "measure" then { id:, kind: "measured", score: { prediction: { score: 0.5 } }, calls: [model_call(request)] }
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
      instruction: request.dig(:predictor, :instructions) || "Described by the host.",
      model: "task",
      messages: [],
      settings: {},
      cache_hit: false,
      duration_ms: 1,
      outcome: "completed"
    }.compact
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
      defaults: { num_retries: 3, lm15_timeout: 600.0, litellm_timeout: 600.0 },
      host: { lms: ["task"], threads: 2, deadline: 0.5 }
    }.merge(changes)
  end
end
