# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Writer, "writing a line" do
  include Support::ChannelPeer

  let(:lost) { Queue.new }

  let(:writer) { described_class.new(requests.last, lose: ->(reason) { reason.tap { lost << _1 } }) }

  it "writes the line whole and runs its block after the last byte" do
    after = []
    reading = quietly { drained(5) }

    expect(writer.put("x" * 300_000, 5) { after << :whole }).to be_nil
    expect([reading.value.bytesize, after]).to eq([300_001, [:whole]])
  end

  it "loses nothing when it is interrupted before its first byte" do
    blocking = quietly { writer.put("y" * 300_000, 30) }

    sleep 0.2

    expect { Timeout.timeout(0.2) { writer.put("z", 30) } }.to raise_error(Timeout::Error)
    blocking.kill
    expect(lost.pop(timeout: 1)).to eq("a line was cut part-way")
    expect(lost).to be_empty
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end

RSpec.describe DSPyRb::Runtime::Channel::Writer, "cutting a line short" do
  include Support::ChannelPeer

  let(:lost) { Queue.new }

  let(:writer) { described_class.new(requests.last, lose: ->(reason) { reason.tap { lost << _1 } }) }

  it "loses the channel when a Timeout cuts the line part-way, then lets the Timeout through" do
    started = now

    expect { Timeout.timeout(0.3) { writer.put("x" * 300_000, 30) } }.to raise_error(Timeout::Error)
    expect([lost.pop(timeout: 1), now - started < 2]).to eq(["a line was cut part-way", true])
  end

  it "gives up, losing the channel, when Python reads nothing for a whole window" do
    started = now

    expect(writer.put("x" * 300_000, 0.3)).to eq("Python read no line within 0.3 s")
    expect([lost.pop(timeout: 1), now - started < 2]).to eq(["Python read no line within 0.3 s", true])
  end

  it "lets Thread#kill end a write waiting on a full pipe" do
    writing = quietly { writer.put("x" * 300_000, 30) }

    sleep 0.2
    writing.kill

    expect(writing.join(2)).to equal(writing)
    expect(lost.pop(timeout: 1)).to eq("a line was cut part-way")
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
