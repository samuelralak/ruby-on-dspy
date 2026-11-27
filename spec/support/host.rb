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
