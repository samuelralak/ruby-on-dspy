# frozen_string_literal: true

require_relative "compiles"

module Conformance
  # rake conformance:live: each model-calling case, compile case and smoke call, under the cap; never a score.
  class Live
    extend Dry::Initializer

    # One cheap model for each provider, and the variable its key comes from.
    PROVIDERS = {
      "openai/gpt-6-luna" => "OPENAI_API_KEY",
      "anthropic/claude-haiku-5-5" => "ANTHROPIC_API_KEY",
      "gemini/gemini-3.1-flash-lite" => "GEMINI_API_KEY"
    }.freeze

    # The most tokens a call writes, so a call's price has a ceiling, and the ledger's margin with it.
    MOST = { max_tokens: 4_000 }.freeze

    # Every request shape, by its name; luna reasons not at all, so it takes any temperature an optimizer sends.
    SHAPES = {
      "OpenAI Responses" => ["openai/gpt-6-luna", { reasoning_effort: "none", **MOST }],
      "OpenAI Chat Completions" => ["openai/gpt-6-luna", { model_type: "chat", reasoning_effort: "none", **MOST }],
      "Anthropic Messages" => ["anthropic/claude-haiku-5-5", MOST],
      "Gemini generateContent" => ["gemini/gemini-3.1-flash-lite", MOST]
    }.freeze
    ADAPTERS = [DSPyRb::Adapter.chat, DSPyRb::Adapter.json, DSPyRb::Adapter.xml].freeze

    # The most rows of a docs evaluate a live run spends on.
    ROWS = 5

    # Set while a live run spends, so its cut and its check of rows touch no other evaluate in the process.
    SPENDING = :conformance_live_spending

    # Fails an evaluate with a failed or unparsed row, which DSPy passes over (dspy/evaluate/evaluate.py:181).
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

    # DSPy's 8 threads are the most calls in flight at once; a docs evaluate, cut to ROWS, has fewer.
    option :ledger, default: proc { Ledger.new(at_once: 8) }
    option :out, default: proc { $stdout }, reader: :private
    option :failures, default: proc { [] }, reader: :private

    # True when every line passed under the cap or is owed, OpenAI not owed; refused without OpenAI's key or a file.
    def run
      keys = PROVIDERS.values.to_h { [_1, env[_1].to_s] }

      refuse(keys)

      Dir.mktmpdir("ruby-on-dspy-live-") { |caches| spend(keys, caches) }
    end

    private

    # Raised before a Python or a request: OpenAI's key unset (the compile cases need it), or a file unfetched.
    def refuse(_keys)
      luna = SHAPES.fetch("OpenAI Responses").first

      raise Missing, "conformance:live needs OPENAI_API_KEY for the compile cases" unless live.include?(luna)

      absent = CASES.select(&:live).flat_map { Fixtures.missing(_1) }.uniq

      return if absent.empty?

      raise Missing, "conformance:live needs #{absent.join(", ")}: run `bundle exec rake conformance:fetch` first"
    end

    def spend(keys, caches)
      stopped = spending(keys, caches) { everything }

      out.puts(*ledger.summary)

      # OpenAI owed leaves the compile cases unrun.
      stopped.nil? && failures.empty? && !ledger.owed.key?(SHAPES.fetch("OpenAI Responses").first)
    ensure
      DSPyRb::Runtime::Registry.shutdown
    end

    # Its block under the ledger, with the keys, caches and row check given: the ledger's reason to stop, or nil.
    def spending(keys, caches, &)
      Support.configure(env: keys.merge(Fixtures::HUGGING_FACE, "DSPY_CACHEDIR" => caches), threads: 8, logging: false)
      Fiber[SPENDING] = true

      ledger.capped { DSPyRb.context(before_call: ledger.method(:gate), on_call: ledger, &) }
    ensure
      Fiber[SPENDING] = nil
    end

    def everything
      (PROVIDERS.keys - live).each { out.puts("skipped: #{_1} (#{PROVIDERS[_1]} not set)") }

      smoke
      compiles

      live.each { cases(_1) }
    end

    # Each provider's model whose key is set; the rest are skipped.
    def live
      PROVIDERS.reject { |_, key| env[key].to_s.empty? }.keys
    end

    # Each compile case on OpenAI Responses alone, whose key the run needs.
    def compiles
      model, options = SHAPES.fetch("OpenAI Responses")

      DSPyRb.config.lm = DSPyRb::LM[model, cache: false, **options]

      Compiles::CASES.each { |kase| report("#{kase.reference} on #{model}", model) { Compiles.failure(kase) } }
    end

    # One question on each shape under each adapter, its answer parsed.
    def smoke
      SHAPES.select { live.include?(_2.first) }.to_a.product(ADAPTERS).each do |(shape, (model, options)), adapter|
        lm = DSPyRb::LM[model, cache: false, **options]

        report("smoke: #{shape}, #{adapter.kind} adapter", model) { asked(lm, adapter) }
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
      DSPyRb.config.lm = DSPyRb::LM[model, cache: false, **SHAPES.values.assoc(model).last]

      CASES.select(&:live).each do |kase|
        report("#{kase.example} on #{model}", model) { failure(kase, Translation.run(kase).last) }
      end
    end

    # Why a case failed, or nil: an error it does not expect, or one it expects, missing.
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

    # Its block's failure, or none; owed, its block not run, once the model's provider has refused for credit.
    def report(what, model)
      failure = yield unless ledger.owed.key?(model)

      return out.puts("owed #{what}") if ledger.owed.key?(model)

      failures << what if failure
      out.puts("#{failure ? "FAILED" : "ok"} #{what}#{": #{failure}" if failure}")
    end
  end
end
