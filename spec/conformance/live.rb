# frozen_string_literal: true

module Conformance
  # rake conformance:live: the Ruby side of each case that calls a model, on each provider, and the per-shape smoke,
  # under the ledger's cap. It checks that each completes and parses, never a score.
  class Live
    extend Dry::Initializer

    # One cheap model for each provider, and the variable its key comes from (design 5.5).
    PROVIDERS = {
      "openai/gpt-4o-mini" => "OPENAI_API_KEY",
      "anthropic/claude-haiku-5-5" => "ANTHROPIC_API_KEY",
      "gemini/gemini-2.5-flash-lite" => "GEMINI_API_KEY"
    }.freeze

    # Every request shape, by its name: the providers' own, and OpenAI's Chat Completions besides.
    SHAPES = {
      "OpenAI Responses" => ["openai/gpt-4o-mini", {}],
      "OpenAI Chat Completions" => ["openai/gpt-4o-mini", { model_type: "chat" }],
      "Anthropic Messages" => ["anthropic/claude-haiku-5-5", {}],
      "Gemini generateContent" => ["gemini/gemini-2.5-flash-lite", {}]
    }.freeze
    ADAPTERS = [DSPyRb::Adapter.chat, DSPyRb::Adapter.json, DSPyRb::Adapter.xml].freeze

    # The rows of a docs evaluate, at most, as design 5.5 cuts them.
    ROWS = 5

    # Cuts each evaluate's devset to ROWS, in the live run's own process alone.
    module Cut
      def [](devset:, **)
        super(devset: devset.first(ROWS), **)
      end
    end

    # Where the keys come from, and nowhere else.
    option :env, default: proc { ENV }, reader: :private
    option :ledger, default: proc { Ledger.new }
    option :out, default: proc { $stdout }, reader: :private
    option :failures, default: proc { [] }, reader: :private

    # True when every case and every smoke call completed under the cap.
    def run
      keys = PROVIDERS.values.to_h { [_1, env[_1].to_s] }
      missing = keys.select { |_, key| key.empty? }.keys

      raise ArgumentError, "conformance:live needs #{missing.join(", ")} in the environment" if missing.any?

      Dir.mktmpdir("dspy-rb-live-") { |caches| spend(keys, caches) }
    end

    private

    def spend(keys, caches)
      configure(keys, caches)
      stopped = catch(Ledger::STOP) { DSPyRb.context(on_call: ledger) { everything } }

      out.puts("stopped: #{stopped}") if stopped
      out.puts(format("spent about $%.4f, by the dated prices", ledger.spent))
      stopped.nil? && failures.empty?
    ensure
      DSPyRb::Runtime::Registry.shutdown
    end

    # The keys and the run's own caches for Python, and each evaluate cut, in this process alone.
    def configure(keys, caches)
      DSPyRb::Evaluate.singleton_class.prepend(Cut)
      Support.configure(env: keys.merge(Fixtures::HUGGING_FACE, "DSPY_CACHEDIR" => caches), threads: 8, logging: false)
    end

    # Nil once all has run, as the ledger's catch gives its reason when it stops.
    def everything
      smoke

      PROVIDERS.each_key { cases(_1) }

      nil
    end

    # One question on each shape under each adapter, its answer parsed.
    def smoke
      SHAPES.to_a.product(ADAPTERS).each do |(shape, (model, options)), adapter|
        report("smoke: #{shape}, #{adapter.kind} adapter", asked(DSPyRb::LM[model, cache: false, **options], adapter))
      end
    end

    # Why one smoke question failed, or nil.
    def asked(lm, adapter)
      answer = DSPyRb.context(lm:, adapter:) { DSPyRb::Predict["question -> answer"].call(question: "Capital of France?") }

      "no answer" if answer.answer.to_s.strip.empty?
    rescue DSPyRb::Error => e
      "#{e.class}: #{e.message}"
    end

    # A case fails at an error of the gem's, DSPy's among them; any other a block raises is the docs code's own, as
    # the stand-in shows it.
    def cases(model)
      DSPyRb.config.lm = DSPyRb::LM[model, cache: false]

      CASES.select(&:live).each do |kase|
        _, errors = Translation.read(kase)
        failed = errors.find { _1.is_a?(DSPyRb::Error) }

        report("#{kase.example} on #{model}", failed && "#{failed.class}: #{failed.message}")
      end
    end

    def report(what, failure)
      failures << what if failure
      out.puts("#{failure ? "FAILED" : "ok"} #{what}#{": #{failure}" if failure}")
    end
  end
end
