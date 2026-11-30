# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Startup, "interrupted while it greets Python" do
  it "ends the Python it spawned, though a Timeout raises no StandardError inside its block" do
    spawned = []

    allow(DSPyRb::Runtime::Child).to receive(:spawn).and_wrap_original do |spawn, *ends, **settings|
      spawn.call(*ends, **settings).tap { spawned << _1 }
    end

    fresh_python do
      expect { Timeout.timeout(0.3) { DSPyRb::Runtime::Registry.current } }.to raise_error(Timeout::Error)
      expect(Support.running?(spawned.first.pid)).to be(false)
    end
  end
end
