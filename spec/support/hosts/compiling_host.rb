# frozen_string_literal: true

module Support
  # A played Python whose compile gives its trainset as one predictor's demos, or on none, state no program can hold.
  module CompilingHost
    UNFIT = "a Ruby program cannot hold the compiled answer's lm"

    def compiling_host
      @compiling_host ||= Host.new(->(request) { compile_reply(request) })
    end

    def compile_reply(request)
      return Support.answer(request) unless request[:kind] == "compile"

      state = { predictors: [{ name: "answer", demos: request[:trainset] }], compiled: false }

      return { id: request[:id], kind: "compiled", state: } if request[:trainset].any?

      { id: request[:id], kind: "unfit", reason: UNFIT, unrecorded: 1, calls: [Support.model_call(request)] }
    end
  end
end
