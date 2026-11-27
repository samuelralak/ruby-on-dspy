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

    def stop = @reply_writer.close

    private

    def serve(answer)
      while (line = @request_reader.gets)
        request = JSON.parse(line, symbolize_names: true)

        @requests << request
        reply = answer.call(request)

        @reply_writer.puts(JSON.generate(reply)) if reply
      end
    end
  end

  module_function

  # A host that answers every request, each output field "ok", and records what it was asked.
  def completing_host = Host.new { |request| Support.answer(request) }

  def answer(request)
    id = request[:id]

    case request[:kind]
    when "hello" then welcome(id)
    when "describe" then { id:, kind: "described", instruction: "Described by the host." }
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

  def calls_asked(host) = host.requests.size.times.map { host.requests.pop }.select { _1[:kind] == "call" }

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
