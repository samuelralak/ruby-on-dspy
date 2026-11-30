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
