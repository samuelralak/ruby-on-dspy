# frozen_string_literal: true

module Support
  # A stand-in host whose every compile gives one predictor's demos back, the program marked compiled.
  module CompilingHost
    DEMO = DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)

    def compiling_host
      @compiling_host ||= Host.new(->(request) { compiled(request) })
    end

    # The compiles it was asked for.
    def compiles
      compiling_host.requests.size.times.map { compiling_host.requests.pop }.select { _1[:kind] == "compile" }
    end

    def compiled(request)
      return Support.answer(request) unless request[:kind] == "compile"

      state = { predictors: [{ name: "answer", demos: [DEMO.wire.to_h] }], compiled: true }

      { id: request[:id], kind: "compiled", state: }
    end
  end
end
