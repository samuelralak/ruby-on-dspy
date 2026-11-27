# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Flights do
  def flight(id) = DSPyRb::Runtime::Flight.new(DSPyRb::Wire::Hello.new(id:, protocol: 2), window: 5)

  it "gives the first loss to every flight it holds, and refuses every later one with it" do
    subject = described_class.new(2)
    held = flight(1).tap { subject.admit(_1) }

    expect([subject.lose("first"), subject.lose("second")]).to eq([true, false])
    expect(held.wait { :missed }.reason).to eq("first")
    expect { subject.admit(flight(2)) }.to raise_error(DSPyRb::Unavailable, "first")
  end

  it "drains at once when nothing is in flight, and finds a flight by its id until it is dropped" do
    subject = described_class.new(1)
    held = flight(3).tap { subject.admit(_1) }

    expect(subject[3]).to equal(held)
    subject.drop(held)
    expect([subject[3], subject.drain(5)]).to eq([nil, nil])
  end
end
