# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Startup, "interrupted while it greets Python" do
  it "ends the Python it spawned, though a Timeout raises no StandardError inside its block" do
    spawned = []
    kept = []

    # Python writes to a pipe the spec holds, and Ruby's end stays open, so its greeting never comes, however fast.
    allow(DSPyRb::Runtime::Child).to receive(:spawn).and_wrap_original do |spawn, env, requests, replies, **settings|
      held, own = IO.pipe

      kept.push(held, replies.dup)

      spawn.call(env, requests, own, **settings).tap { spawned << _1 }
    ensure
      own&.close
    end

    fresh_python do
      expect { Timeout.timeout(1) { DSPyRb::Runtime::Registry.current } }.to raise_error(Timeout::Error)
      expect(Support.running?(spawned.first.pid)).to be(false)
    end
  ensure
    kept&.each(&:close)
  end
end

RSpec.describe DSPyRb::Runtime::Startup, "with a Python that ends before it greets" do
  it "raises at once, its reason on stderr, rather than waiting out the greeting's window" do
    Dir.mktmpdir do |folder|
      python = File.join(folder, "python")

      File.write(python, "#!/bin/sh\necho 'No module named dspy' >&2\nexit 1\n")
      File.chmod(0o755, python)
      allow(DSPyRb::Setup::Environment).to receive(:python).and_return(python)
      start = -> { described_class.start(threads: 1, env: DSPyRb.config.env, logging: false, cache: {}) }

      expect { Support.quietly(&start).value }
        .to raise_error(DSPyRb::Unavailable).and output(/No module named dspy/).to_stderr_from_any_process
    end
  end
end
