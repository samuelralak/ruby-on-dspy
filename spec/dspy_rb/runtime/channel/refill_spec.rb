# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Refill, "adopting a nested callback's calls" do
  it "sends back what changed after the nested answer refilled them, so a list put back shows, beside one uncopied" do
    steps = ["first"]
    loop = []
    nested = described_class.new
    refill = described_class.new

    nested.gave(5, { steps:, loop: }, { steps: ["first"], loop: [] })
    steps << "tool"
    loop << loop
    refill.adopt(nested)
    steps.pop

    expect(refill.changed.map(&:to_h)).to eq([{ inputs: [{ request: 5, name: "steps" }], value: ["first"] }])
  end
end
