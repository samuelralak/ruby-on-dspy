# frozen_string_literal: true

RSpec.describe DSPyRb::Wire::Types, "Path" do
  it "names a file in full, since Python's working folder may not be Ruby's" do
    expect(described_class::Path["out/results.json"]).to eq(File.join(Dir.pwd, "out/results.json"))
    expect(described_class::Path["/tmp/results.json"]).to eq("/tmp/results.json")
    expect(described_class::Path.valid?(42)).to be(false)
  end

  it "takes a Pathname, or anything with to_path or to_str, as File does" do
    given = [Pathname("out/a.json"), Struct.new(:to_path).new("out/a.json"), Struct.new(:to_str).new("out/a.json")]

    expect(given.map { described_class::Path[_1] }).to eq([File.join(Dir.pwd, "out/a.json")] * 3)
  end

  it "refuses an empty path, which would name Ruby's working folder" do
    expect(["", Pathname("")].map { described_class::Path.valid?(_1) }).to eq([false, false])
  end
end

RSpec.describe DSPyRb::Wire::Types, "Constant" do
  it "takes a class's name as code writes it, and no other text" do
    expect(["Crm::Contact", "crm", "::File", "Crm::", "Bé", nil].map { described_class::Constant.valid?(_1) })
      .to eq([true, false, false, false, false, false])
  end
end
