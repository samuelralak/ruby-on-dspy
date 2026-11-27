# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Startup, "interrupted while it greets Python" do
  it "ends what it started, though a Timeout raises no StandardError inside its block" do
    host = Support::Host.new { nil }

    fresh_python(attach: host.attach) do
      expect { Timeout.timeout(0.3) { DSPyRb::Runtime::Registry.current } }.to raise_error(Timeout::Error)
      expect(host.ended?).to be(true)
    end
  end
end
