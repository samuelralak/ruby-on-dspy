# frozen_string_literal: true

module Conformance
  # Runs each case's translation through dspy-rb and DSPy's own docs code through reference.py, on the stand-in.
  module Harness
    REFERENCE = File.join(Support::ROOT, "python", "conformance", "reference.py")
    VARIABLES = Support::KEYS.merge(Fixtures::HUGGING_FACE).freeze
    GOLDEN = File.join(__dir__, "golden", DSPyRb::DSPY_VERSION)

    # The docs' own model, which no first case replaces with one of its own.
    MODEL = "openai/gpt-4o-mini"

    class << self
      def start
        @saved = DSPyRb.config.to_h.slice(:lm, :adapter, :env, :threads)

        DSPyRb::Runtime::Registry.shutdown
        Support.configure(lm:, adapter: nil, env: VARIABLES, threads: 8)
        started
        FileUtils.mkdir_p(Fixtures.files)

        # Run where the fetched files are, as the docs code opens them by name.
        command = [DSPyRb::Setup::Environment.python, "-I", REFERENCE]

        @reference = IO.popen(VARIABLES, command, "r+", chdir: Fixtures.files)
      end

      def stop
        @reference.close
        DSPyRb::Runtime::Registry.shutdown(0)
        Support.configure(**@saved)
      end

      def ruby(kase)
        Support.script(*kase.script)

        { outcomes: Translation.read(kase).first, requests: }
      end

      def python(kase)
        Support.script(*kase.script)
        @reference.puts(JSON.generate(line(kase)))
        answer = JSON.parse(Support.line(@reference, 120))

        { outcomes: answer.fetch("outcomes") { answer }, requests: }
      end

      private

      def lm
        DSPyRb::LM[MODEL, api_base: "#{Support.provider}/v1", cache: false, num_retries: 0]
      end

      # Its Python started now with its output aside: DSPy draws an evaluate's progress and table on its stdout, which
      # the gem sends to stderr, and the docs examples ask for both.
      def started
        shown = $stderr.dup

        FileUtils.mkdir_p(Support::CACHES)
        $stderr.reopen(File.join(Support::CACHES, "conformance-python.log"), "a")
        DSPyRb.start
      ensure
        $stderr.reopen(shown)
      end

      # One line for reference.py: the blocks in page order, what stands in for some, and the LM Ruby's side had.
      def line(kase)
        {
          blocks: Docs.chain(kase),
          swaps: kase.swaps.to_h { [_1.block, _1.python] },
          given: kase.given ? [kase.given.python] : [],
          outcomes: kase.outcomes,
          lm: lm.description.to_h
        }
      end

      # Calls made at once arrive in any order, so every case's are compared sorted.
      def requests
        Support.recorded.sort_by { _1["body"] }
      end
    end
  end
end
