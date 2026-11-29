# frozen_string_literal: true

module Parity
  # Runs each case through dspy-rb and through its Python reference, on the one stand-in provider.
  module Harness
    REFERENCE = File.join(Support::ROOT, "python", "tests", "support", "parity", "reference.py")
    VARIABLES = Support::KEYS.merge("PARITY_TASK_KEY" => "parity-task-key", **Support::HUGGING_FACE).freeze
    GOLDEN = File.join(Support::ROOT, "spec", "fixtures", "golden", "parity", DSPyRb::DSPY_VERSION)

    # Headers no program decides, which could differ between two runs of one program and so are not compared. None
    # does today, through lm15 or LiteLLM, on any provider: every header is compared, and one that comes to vary by run
    # alone goes here with its reason.
    VOLATILE = [].freeze

    class << self
      def start
        @saved = DSPyRb.config.to_h.slice(:lm, :adapter, :env, :threads)
        @ruby = {}

        DSPyRb::Runtime::Registry.shutdown
        Support.configure(env: VARIABLES, threads: 8)
        @reference = IO.popen(VARIABLES, [DSPyRb::Setup::Environment.python, "-I", REFERENCE], "r+")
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

      # A control's first departure from its case: what it raised, its requests' count, bodies or headers, its outcomes.
      def difference(kase, control)
        raised = errors(control) - errors(kase)

        return "raised #{raised.join(", ")}" if raised.any?

        departure(kase[:requests], control[:requests]) ||
          (kase[:outcomes] == control[:outcomes] ? "nothing" : "gave other outcomes")
      end

      # Each model call's instruction must be the raw text its predictor holds; a judge's calls hold their own, and a
      # direct call none.
      def misreported(kase, result)
        result[:outcomes].zip(result[:calls]).flat_map do |outcome, calls|
          calls.reject { reported?(kase, outcome["instructions"], _1) }
        end
      end

      private

      def reported?(kase, held, call)
        return call.instruction.nil? if kase.direct && call.component.nil?

        kase.judges.include?(call.component) || call.instruction == held.fetch(call.component || held.keys.first)
      end

      def run_ruby(kase)
        Support.script(*kase.script)
        Support.configure(lm: lm(kase), adapter: kase.adapter)

        program = kase.program.call
        results = kase.runs.map { |run| Support::Bounded.new { outcome(program, run) } }.map(&:value)

        { outcomes: results.map(&:first), calls: results.map(&:last), requests: requests(kase, kase.runs) }
      end

      def outcome(program, run)
        built = run.texts ? program.with_instructions(run.texts) : program
        held = instructions(built)
        calls = []

        DSPyRb.context(on_call: ->(call) { calls << call }) do
          [{ "outputs" => JSON.parse(JSON.generate(built.call(**run.inputs).to_h)), "instructions" => held }, calls]
        end
      rescue DSPyRb::DSPyError => e
        [{ "error" => e.python_class, "instructions" => held }, calls]
      end

      # A lone predictor goes by the name DSPy's named_predictors gives it.
      def instructions(program)
        case program
        when Programs::Evaluated then instructions(program.program)
        when Programs::Generating then {}
        when DSPyRb::Module then program.instructions
        when DSPyRb::ChainOfThought then { "predict" => program.instruction }
        when DSPyRb::ReAct then { "react" => program.instruction }
        else { "self" => program.instruction }
        end
      end

      def lm(kase, control = nil)
        options = control&.options || kase.options
        key = control&.attributes&.key?(:api_key_env) ? control.api_key_env : kase.api_key_env
        base = kase.model.start_with?("openai/") ? "#{Support.provider}/v1" : Support.provider

        DSPyRb::LM[kase.model, api_base: base, cache: false, num_retries: 0, **options, api_key_env: key]
      end

      def adapter(kase, control)
        control&.adapter || kase.adapter
      end

      # One line for reference.py: the reference to build, and the same LM, adapter and runs Ruby's side had.
      def line(kase, control, runs)
        {
          reference: control&.reference || kase.reference,
          lm: lm(kase, control).description.to_h,
          adapter: adapter(kase, control)&.to_h,
          runs: runs.map(&:to_h)
        }
      end

      # Calls made at once arrive in any order, so they are compared sorted.
      def requests(kase, runs)
        recorded = Support.recorded.map { kase.seen_request(_1.merge("headers" => _1["headers"].except(*VOLATILE))) }

        runs.size > 1 || kase.at_once ? recorded.sort_by { _1["body"] } : recorded
      end

      def errors(result)
        result[:outcomes].filter_map { _1["error"] }
      end

      def departure(sent, other)
        return "made #{other.size} requests, not #{sent.size}" if sent.size != other.size
        return "sent other bodies" if sent.map { _1["body"] } != other.map { _1["body"] }

        "sent other headers" if sent.map { _1["headers"] } != other.map { _1["headers"] }
      end
    end
  end
end
