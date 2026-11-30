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
      "gemini/gemini-3.1-flash-lite" => "GEMINI_API_KEY"
    }.freeze

    # Every request shape, by its name: the providers' own, and OpenAI's Chat Completions besides.
    SHAPES = {
      "OpenAI Responses" => ["openai/gpt-4o-mini", {}],
      "OpenAI Chat Completions" => ["openai/gpt-4o-mini", { model_type: "chat" }],
      "Anthropic Messages" => ["anthropic/claude-haiku-5-5", {}],
      "Gemini generateContent" => ["gemini/gemini-3.1-flash-lite", {}]
    }.freeze
    ADAPTERS = [DSPyRb::Adapter.chat, DSPyRb::Adapter.json, DSPyRb::Adapter.xml].freeze

    # The rows of a docs evaluate, at most, as design 5.5 cuts them.
    ROWS = 5

    # Set while a live run spends, so its cut and its check of rows touch no other evaluate in the process.
    SPENDING = :conformance_live_spending

    # Fails an evaluate any of whose rows failed or did not parse: DSPy gives such a row an empty prediction
    # (dspy/evaluate/evaluate.py:181) and goes on.
    module Rows
      def call(...)
        result = super
        failed = result.results.count { |_, prediction, _| prediction.to_h.empty? }

        return result if failed.zero?

        raise RowsFailed, "#{failed} of #{result.results.size} rows failed or did not parse"
      end
    end

    # Cuts each evaluate's devset to ROWS while a live run spends, and checks that one's rows alone.
    module Cut
      def [](devset:, **)
        return super unless Fiber[SPENDING]

        super(devset: devset.first(ROWS), **).tap { _1.singleton_class.prepend(Rows) }
      end
    end

    DSPyRb::Evaluate.singleton_class.prepend(Cut)

    # Lets the ledger's Over end the run, where a block's other errors are shown and the next block runs.
    module Stopping
      def ran(block)
        raised = super

        raise raised if raised.is_a?(Ledger::Over)

        raised
      end
    end

    Translation.prepend(Stopping)

    # Where the keys come from, and nowhere else.
    option :env, default: proc { ENV }, reader: :private

    # An evaluate's rows, cut to ROWS, are the most calls in flight at once, each making one call at a time.
    option :ledger, default: proc { Ledger.new(at_once: ROWS) }
    option :out, default: proc { $stdout }, reader: :private
    option :failures, default: proc { [] }, reader: :private

    # True when every case and every smoke call completed under the cap; refused before anything starts when a key, or
    # a file a case reads, is missing.
    def run
      keys = PROVIDERS.values.to_h { [_1, env[_1].to_s] }

      refuse(keys)

      Dir.mktmpdir("dspy-rb-live-") { |caches| spend(keys, caches) }
    end

    private

    # Raised before a Python or a request: each key unset, and each file a case reads that no fetch has downloaded.
    def refuse(keys)
      unset = keys.select { |_, key| key.empty? }.keys

      raise Missing, "conformance:live needs #{unset.join(", ")} in the environment" if unset.any?

      absent = CASES.select(&:live).flat_map { Fixtures.missing(_1) }.uniq

      return if absent.empty?

      raise Missing, "conformance:live needs #{absent.join(", ")}: run `bundle exec rake conformance:fetch` first"
    end

    def spend(keys, caches)
      stopped = spending(keys, caches) { everything }

      out.puts("stopped: #{stopped}") if stopped
      out.puts(format("spent about $%.4f, by the dated prices", ledger.spent))
      stopped.nil? && failures.empty?
    ensure
      DSPyRb::Runtime::Registry.shutdown
    end

    # Its block under the ledger, the keys and the run's own caches given to Python, the cut and the check of rows on:
    # the ledger's reason to stop, or nil.
    def spending(keys, caches, &)
      Support.configure(env: keys.merge(Fixtures::HUGGING_FACE, "DSPY_CACHEDIR" => caches), threads: 8, logging: false)
      Fiber[SPENDING] = true

      ledger.capped { DSPyRb.context(on_call: ledger, &) }
    ensure
      Fiber[SPENDING] = nil
    end

    def everything
      smoke

      PROVIDERS.each_key { cases(_1) }
    end

    # One question on each shape under each adapter, its answer parsed.
    def smoke
      SHAPES.to_a.product(ADAPTERS).each do |(shape, (model, options)), adapter|
        report("smoke: #{shape}, #{adapter.kind} adapter", asked(DSPyRb::LM[model, cache: false, **options], adapter))
      end
    end

    # Why one smoke question failed, or nil.
    def asked(lm, adapter)
      predictor = DSPyRb::Predict["question -> answer"]
      answer = DSPyRb.context(lm:, adapter:) { predictor.call(question: "Capital of France?") }

      "no answer" if answer.answer.to_s.strip.empty?
    rescue DSPyRb::Error => e
      "#{e.class}: #{e.message}"
    end

    def cases(model)
      DSPyRb.config.lm = DSPyRb::LM[model, cache: false]

      CASES.select(&:live).each do |kase|
        _, raised = Translation.run(kase)

        report("#{kase.example} on #{model}", failure(kase, raised))
      end
    end

    # Why a case failed, or nil: an error it does not expect, or one it expects, missing. A case expects only what
    # DSPy's docs code raises on the stand-in too.
    def failure(kase, raised)
      error = raised.find { |block, each| unexpected?(kase, block, each) }&.last

      return "#{error.class}: #{error.message}" if error

      missing = kase.raises.keys - raised.map(&:first)

      "#{missing.join(", ")} raised no #{missing.map { kase.raises[_1] }.join(", ")}" if missing.any?
    end

    # An error of the gem's, DSPy's among them, or one of a class its case does not expect of that block.
    def unexpected?(kase, block, error)
      error.is_a?(DSPyRb::Error) || kase.raises[block] != Translation.raised(block, error)["class"]
    end

    def report(what, failure)
      failures << what if failure
      out.puts("#{failure ? "FAILED" : "ok"} #{what}#{": #{failure}" if failure}")
    end
  end
end
