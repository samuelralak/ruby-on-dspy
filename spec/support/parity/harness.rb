# frozen_string_literal: true

module Parity
  # Runs each case through ruby-on-dspy and through its Python reference, on the one stand-in provider.
  module Harness
    REFERENCE = File.join(Support::ROOT, "python", "tests", "support", "parity", "reference.py")
    VARIABLES = Support::KEYS.merge("PARITY_TASK_KEY" => "parity-task-key", **Support::HUGGING_FACE).freeze
    GOLDEN = File.join(Support::ROOT, "spec", "fixtures", "golden", "parity", DSPyRb::DSPY_VERSION)

    # Headers that vary between runs, so are not compared, each with its reason; none does, through lm15 or LiteLLM.
    VOLATILE = [].freeze

    class << self
      def start
        @saved = DSPyRb.config.to_h.slice(:lm, :adapter, :env, :threads)
        @ruby = {}

        DSPyRb::Runtime::Registry.shutdown
        Support.configure(env: VARIABLES, threads: 8)
        @reference = IO.popen(VARIABLES, [DSPyRb::Setup::Environment.python, "-I", REFERENCE], "r+")
        Support.started_unheard
      end

      def stop
        @reference.close
        DSPyRb::Runtime::Registry.shutdown(0)
        Support.configure(**@saved)
      end

      # Run once a case, since every control is held up against it.
      def ruby(kase)
        @ruby[kase.name] ||= kase.seen(run_ruby(kase))
      end

      def python(kase, control = nil)
        runs = control&.runs || kase.runs

        Support.script(*kase.script)
        @reference.puts(JSON.generate(line(kase, control, runs)))
        answer = kase.seen(JSON.parse(Support.line(@reference, 120)))

        { outcomes: answer.fetch("outcomes"), warnings: answer.fetch("warnings"), requests: requests(kase, runs) }
      end

      private

      def run_ruby(kase)
        Support.script(*kase.script)
        Support.configure(lm: lm(kase), adapter: kase.adapter)

        gated = []
        results = runs(kase, gated)

        { outcomes: results.map(&:first), calls: results.map(&:last), gated:, requests: requests(kase, kase.runs) }
      end

      # Each run on a thread of its own, as an app's threads call at once; a gated case's under a gate keeping ids.
      def runs(kase, let_go)
        program = kase.program.call
        lock = Mutex.new
        gate = (->(pending) { lock.synchronize { let_go << pending.id } } if kase.gated)

        DSPyRb.context(before_call: gate) do
          kase.runs.map { |run| Support::Bounded.new { outcome(program, run) } }.map { _1.value(kase.wait) }
        end
      end

      # Its outputs as the gem carries them, each medium by its fields, as reference.py dumps DSPy's.
      def outcome(program, run)
        built = run.texts ? program.with_instructions(run.texts) : program
        held = instructions(built)
        calls = []

        DSPyRb.context(on_call: ->(call) { calls << call }) do
          outputs = DSPyRb::Values::Types.carried(built.call(**run.inputs).to_h)

          [{ "outputs" => JSON.parse(JSON.generate(outputs)), "instructions" => held }, calls]
        end
      rescue DSPyRb::DSPyError => e
        [{ "error" => e.python_class, "instructions" => held }, calls]
      end

      # A lone predictor goes by the name DSPy's named_predictors gives it.
      def instructions(program)
        case program
        when Programs::Evaluated, Programs::Compiled, Programs::Saved, Programs::Stored
          instructions(program.program)
        when Programs::Generating then {}
        when DSPyRb::Module then program.instructions
        when DSPyRb::ChainOfThought then { "predict" => program.instruction }
        when DSPyRb::ReAct then { "react" => program.instruction }
        else { "self" => program.instruction }
        end
      end

      # The LM a case runs on, or its control's: a DummyLM of its answers, else its model on the stand-in provider.
      def lm(kase, control = nil)
        kase.answers ? dummy_lm(kase, control) : provider_lm(kase, control)
      end

      def dummy_lm(kase, control)
        DSPyRb::DummyLM[control&.answers || kase.answers, **(control&.options || kase.options)]
      end

      def provider_lm(kase, control)
        options = control&.options || kase.options
        key = control&.attributes&.key?(:api_key_env) ? control.api_key_env : kase.api_key_env
        base = kase.model.start_with?("openai/") ? "#{Support.provider}/v1" : Support.provider

        DSPyRb::LM[kase.model, api_base: base, cache: false, num_retries: 0, **options, api_key_env: key]
      end

      def adapter(kase, control)
        control&.attributes&.key?(:adapter) ? control.adapter : kase.adapter
      end

      # One line for reference.py: the reference to build, and the same LM, adapter, runs and source Ruby's side had.
      def line(kase, control, runs)
        {
          reference: control&.reference || kase.reference,
          lm: lm(kase, control).description.to_h,
          adapter: adapter(kase, control)&.to_h,
          runs: runs.map(&:to_h),
          source: kase.source
        }
      end

      # Calls made at once arrive in any order, so they are compared sorted.
      def requests(kase, runs)
        recorded = Support.recorded.map { kase.seen_request(_1.merge("headers" => _1["headers"].except(*VOLATILE))) }

        runs.size > 1 || kase.at_once ? recorded.sort_by { _1["body"] } : recorded
      end
    end
  end
end
