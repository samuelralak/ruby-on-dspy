# frozen_string_literal: true

module Support
  # A stand-in host whose every compile gives one predictor's demos back, the program marked compiled.
  module CompilingHost
    DEMO = DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)

    # What a compile on no trainset gives here, after a model call: state no Ruby program can hold.
    UNFIT = "a Ruby program cannot hold the compiled answer's lm"

    def compiling_host
      @compiling_host ||= Host.new(->(request) { compiled(request) })
    end

    # The compiles it was asked for.
    def compiles
      compiling_host.requests.size.times.map { compiling_host.requests.pop }.select { _1[:kind] == "compile" }
    end

    def compiled(request)
      return Support.answer(request) unless request[:kind] == "compile"

      id = request[:id]
      calls = [Support.model_call(request)]
      state = { predictors: [{ name: "answer", demos: [DEMO.wire.to_h] }], compiled: true }

      return { id:, kind: "unfit", reason: UNFIT, unrecorded: 1, calls: } if request[:trainset].empty?

      { id:, kind: "compiled", state: }
    end
  end
end
