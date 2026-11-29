# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Watchdog do
  let(:watchdog) { described_class.new(0.2) }

  it "runs out once its window passes with no line, and a line starts the window again" do
    expect([watchdog.alive?, watchdog.remaining]).to match([true, be_between(0.1, 0.2)])

    sleep 0.3

    expect([watchdog.alive?, watchdog.remaining]).to eq([false, 0])

    watchdog.touch

    expect([watchdog.alive?, watchdog.remaining]).to match([true, be_between(0.1, 0.2)])
  end

  it "waits while any callback is served, however long, and starts again once the last one ends" do
    watchdog.hold do
      watchdog.hold { nil }

      sleep 0.3

      expect([watchdog.alive?, watchdog.remaining]).to eq([true, 0.2])
    end

    expect([watchdog.alive?, watchdog.remaining]).to match([true, be_between(0.1, 0.2)])
  end

  it "starts again after a callback that raises, leaving no wait held" do
    expect { watchdog.hold { raise "the callback failed" } }.to raise_error(RuntimeError, "the callback failed")

    sleep 0.3

    expect(watchdog.alive?).to be(false)
  end
end
