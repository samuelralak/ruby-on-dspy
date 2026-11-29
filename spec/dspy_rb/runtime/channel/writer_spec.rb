# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Writer, "writing a line" do
  include Support::ChannelPeer

  let(:lost) { Queue.new }

  let(:writer) { described_class.new(requests.last, lose: ->(reason) { reason.tap { lost << _1 } }) }

  it "writes the line whole and runs its block after the last byte" do
    after = []
    reading = quietly { drained(5) }

    expect(quietly { writer.put("x" * 300_000) { after << :whole } }.value).to be_nil
    expect([reading.value.bytesize, after]).to eq([300_001, [:whole]])
  end

  it "keeps writing to a Python that reads slowly, each byte it takes starting the stall bound again" do
    stub_const("#{described_class}::STALL", 0.4)
    reading = quietly { slowly }

    expect(quietly { writer.put("x" * 300_000) }.value).to be_nil
    expect([reading.value, lost.empty?]).to eq([300_001, true])
  end

  # Reads a line in small pieces, a pause before each, so the whole line takes longer than one stall bound.
  def slowly
    text = +""

    text << sleep(0.1).then { requests.first.readpartial(16_384) } until text.end_with?("\n")
    text.bytesize
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Writer, "interrupted" do
  include Support::ChannelPeer

  let(:lost) { Queue.new }

  let(:writer) { described_class.new(requests.last, lose: ->(reason) { reason.tap { lost << _1 } }) }

  it "finishes a line a Timeout lands in, then lets the Timeout through, losing nothing" do
    after = []
    reading = quietly { sleep(0.5).then { drained(5) } }

    expect { quietly { Timeout.timeout(0.1) { writer.put("x" * 300_000) { after << :whole } } }.value }
      .to raise_error(Timeout::Error)

    expect([reading.value.bytesize, after, lost.empty?]).to eq([300_001, [:whole], true])
  end

  it "finishes a line when its thread is killed, then ends the thread, losing nothing" do
    writing = quietly { writer.put("x" * 300_000) }

    sleep 0.2
    writing.kill

    expect(writing.join(0.3)).to be_nil
    expect([drained(5).bytesize, writing.join(2)]).to eq([300_001, writing])
    expect(lost).to be_empty
  end

  it "lets a Timeout end the wait for another thread's line, which nothing cuts" do
    blocking = quietly { writer.put("y" * 300_000) }

    sleep 0.2

    expect { quietly { Timeout.timeout(0.2) { writer.put("z") } }.value }.to raise_error(Timeout::Error)
    expect([drained(5).bytesize, blocking.value, requests.first.wait_readable(0.3)]).to eq([300_001, nil, nil])
    expect(lost).to be_empty
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Writer, "given a Python that stops reading" do
  include Support::ChannelPeer

  let(:lost) { Queue.new }

  let(:writer) { described_class.new(requests.last, lose: ->(reason) { reason.tap { lost << _1 } }) }

  it "loses the channel once Python takes nothing for the stall bound, a short one fixed for every line" do
    stub_const("#{described_class}::STALL", 0.3)
    started = now

    expect(quietly { writer.put("x" * 300_000) }.value).to eq("Python read nothing for 0.3 s")
    expect([lost.pop(timeout: 1), now - started < 2]).to eq(["Python read nothing for 0.3 s", true])
  end

  it "lets a Timeout through once the stall bound has passed, the channel lost" do
    stub_const("#{described_class}::STALL", 0.5)
    started = now

    expect { quietly { Timeout.timeout(0.1) { writer.put("x" * 300_000) } }.value }.to raise_error(Timeout::Error)
    expect([lost.pop(timeout: 1), (0.4..2).cover?(now - started)]).to eq(["Python read nothing for 0.5 s", true])
  end

  it "ends a write waiting on the pipe within a pause when the pipe closes" do
    writing = quietly { writer.put("x" * 300_000) }

    sleep 0.2
    started = now
    closing = quietly { writer.close }

    expect([writing.value, closing.value, now - started < 2]).to eq(["the request pipe is closed (IOError)", nil, true])
  end

  def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
