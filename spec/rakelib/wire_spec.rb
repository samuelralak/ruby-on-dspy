# frozen_string_literal: true

require_relative "../../rakelib/wire/manifest"

RSpec.describe DSPyRb::Wire::Manifest, "its files" do
  it "keeps both files Python reads as the structs define them now" do
    expect(described_class.stale).to be_empty
  end

  it "ships every file it writes" do
    gem = Gem::Specification.load(File.join(Support::ROOT, "dspy-rb.gemspec"))
    written = described_class.files.keys.map { _1.delete_prefix("#{Support::ROOT}/") }

    expect(gem.files).to include(*written)
  end
end

RSpec.describe DSPyRb::Wire::Manifest, "its shapes" do
  it "holds every shape a request or a reply holds, each key with whether it is required" do
    shapes = described_class.to_h["shapes"]

    expect(shapes.keys).to include("Field", "LM", "HostLM", "Call", "Usage", "Stop")
    expect(shapes["CallRequest"].transform_values { _1["required"] }).to eq(
      "id" => true,
      "kind" => true,
      "predictor" => true,
      "component" => false,
      "lm" => true,
      "adapter" => false,
      "inputs" => true
    )
  end

  it "renders each shape as a frozen dataclass, its omittable keys None and its kind fixed" do
    expect(DSPyRb::Wire::PythonViews.render(described_class.to_h)).to include(<<~PYTHON)
      @dataclass(frozen=True, kw_only=True, slots=True)
      class Refused:
          """The wire's Refused, as the struct DSPyRb::Wire::Refused defines it."""

          id: int | None = None
          kind: Literal["refused"] = "refused"
          reason: str
    PYTHON
  end
end

RSpec.describe DSPyRb::Wire::Manifest, "its constraints" do
  def value(shape, key) = described_class.to_h["shapes"].fetch(shape).fetch(key).fetch("value")

  it "carries each struct's constraints, so Python's reader refuses what Ruby's would" do
    expect(value("Call", "model")).to eq("type" => "string", "constraints" => { "min_size" => 1 })
    expect(value("Completed", "id")).to eq("type" => "integer", "constraints" => { "gteq" => 1 })
    expect(value("Usage", "prompt_tokens")).to eq("type" => "integer", "constraints" => { "gteq" => 0 })
    expect(value("Message", "text")).to eq("type" => "string")
  end

  it "refuses a constraint it cannot write, rather than dropping it" do
    odd = DSPyRb::Wire::Types::Strict::String.constrained(format: /x/)

    expect { described_class.send(:descriptor, odd) }.to raise_error(KeyError, /format/)
  end
end
