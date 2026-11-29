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
end
