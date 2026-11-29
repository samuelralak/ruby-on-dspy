# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Traffic do
  def exchange(id)
    DSPyRb::Runtime::Channel::Exchange.new(DSPyRb::Wire::Hello.new(id:, protocol: 2), window: 5)
  end

  it "gives the first loss to every exchange it holds, and refuses every later one with it" do
    subject = described_class.new(2)
    held = exchange(1).tap { subject.admit(_1) }

    expect([subject.lose("first"), subject.lose("second")]).to eq([true, false])
    expect(held.wait { :missed }.reason).to eq("first")
    expect { subject.admit(exchange(2)) }.to raise_error(DSPyRb::Unavailable, "first")
  end

  it "starts an exchange's window as it is admitted, so a wait for room past its window costs it nothing" do
    subject = described_class.new(1)
    late = DSPyRb::Runtime::Channel::Exchange.new(DSPyRb::Wire::Hello.new(id: 4, protocol: 2), window: 0.3)

    sleep 0.4
    subject.admit(late)

    quietly { sleep(0.1).then { late.deliver(:reply) } }

    expect(late.wait { :silent }).to eq(:reply)
  end

  it "drains at once when nothing is open, and finds an exchange by its id until it is dropped" do
    subject = described_class.new(1)
    held = exchange(3).tap { subject.admit(_1) }

    expect(subject[3]).to equal(held)
    subject.drop(held)
    expect([subject[3], subject.drain(5)]).to eq([nil, nil])
  end
end
