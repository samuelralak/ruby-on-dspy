# frozen_string_literal: true

require_relative "stand_in"

module Conformance
  # Runs each case's translation through dspy-rb and DSPy's own docs code through reference.py, on the stand-in.
  module Harness
    REFERENCE = File.join(Support::ROOT, "python", "tests", "support", "conformance", "reference.py")
    VARIABLES = Support::KEYS.merge(Fixtures::HUGGING_FACE).freeze
    GOLDEN = File.join(Support::ROOT, "spec", "fixtures", "golden", "conformance", DSPyRb::DSPY_VERSION)

    # The docs' own model, which no first case replaces with one of its own.
    MODEL = "openai/gpt-4o-mini"

    class << self
      def start
        @saved = DSPyRb.config.to_h.slice(:lm, :adapter, :env, :threads)

        DSPyRb::Runtime::Registry.shutdown
        Support.configure(lm: DSPyRb::LM[MODEL, **StandIn.options(MODEL)], adapter: nil, env: VARIABLES, threads: 8)

        logged { DSPyRb.start }

        @reference = spawned
      end

      def stop
        @reference.close
        DSPyRb::Runtime::Registry.shutdown(0)
        Support.configure(**@saved)
      end

      # The translation's outcomes, the error each of its blocks raised, and its requests.
      def ruby(kase)
        Support.script(*kase.script)

        translation, raised = Translation.run(kase)

        {
          outcomes: Translation.outcomes(kase, translation, method(:described)),
          raised: raised.map { Translation.raised(*_1) },
          requests: requests(kase)
        }
      end

      def python(kase)
        Support.script(*kase.script)
        answer = asked(line(kase))

        { outcomes: answer.fetch("outcomes") { answer }, raised: answer["raised"], requests: requests(kase) }
      end

      # What the reference gives for `given`'s codes alone, each run as a fragment's is, and the outcomes it names.
      def probe(given, outcomes)
        asked({ blocks: [], swaps: {}, given:, outcomes:, lm: DSPyRb.config.lm.description.to_h })
      end

      # Its block, a Python the gem starts in it writing to a log in the run's caches: DSPy draws an evaluate's
      # progress and table on its stdout, which the gem sends to stderr, and the docs examples ask for both.
      def logged
        shown = $stderr.dup

        FileUtils.mkdir_p(Support::CACHES)
        $stderr.reopen(File.join(Support::CACHES, "conformance-python.log"), "a")
        yield
      ensure
        $stderr.reopen(shown)
      end

      private

      # The reference, run where the fetched files are, as the docs code opens them by name.
      def spawned
        FileUtils.mkdir_p(Fixtures.files)
        command = [DSPyRb::Setup::Environment.python, "-I", REFERENCE, JSON.generate(StandIn.description)]

        IO.popen(VARIABLES, command, "r+", chdir: Fixtures.files)
      end

      # Ruby's program as DSPy builds it from the gem's description, read as the reference reads a docs program.
      def described(program)
        asked({ describe: DSPyRb::Wire.write(DSPyRb::Wire::Describe.new(id: 1, predictor: program.predictor)) })
          .fetch("described")
      end

      def asked(line)
        @reference.puts(JSON.generate(line))

        JSON.parse(Support.line(@reference, 120))
      end

      # One line for reference.py: the blocks in page order, what stands in for some, and the LM Ruby's side had.
      def line(kase)
        {
          blocks: Docs.chain(kase),
          swaps: kase.swaps.to_h { [_1.block, _1.python] },
          given: kase.given ? [kase.given.python] : [],
          outcomes: kase.outcomes,
          lm: DSPyRb.config.lm.description.to_h
        }
      end

      # In the order made; a concurrent case's calls arrive in any order, so its are compared sorted.
      def requests(kase)
        recorded = Support.recorded

        kase.concurrent ? recorded.sort_by { _1["body"] } : recorded
      end
    end
  end
end

# A group that asks the reference starts the harness once, for all its examples.
RSpec.shared_context "with the harness running" do
  include_context "with every LM on the stand-in"

  before(:all) { Conformance::Harness.start }

  after(:all) { Conformance::Harness.stop }
end
