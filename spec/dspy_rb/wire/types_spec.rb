# frozen_string_literal: true

RSpec.describe DSPyRb::Wire::Types, "Path" do
  it "names a file in full, since Python's working folder may not be Ruby's" do
    expect(described_class::Path["out/results.json"]).to eq(File.join(Dir.pwd, "out/results.json"))
    expect(described_class::Path["/tmp/results.json"]).to eq("/tmp/results.json")
    expect(described_class::Path.valid?(42)).to be(false)
  end
end
