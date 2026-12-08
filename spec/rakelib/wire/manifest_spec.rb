# frozen_string_literal: true

require_relative "../../../rakelib/wire/manifest"

RSpec.describe DSPyRb::Wire::Manifest, "its files" do
  it "keeps both files Python reads as the structs define them now" do
    expect(described_class.stale).to be_empty
  end

  it "ships every file it writes" do
    gem = Gem::Specification.load(File.join(Support::ROOT, "ruby-on-dspy.gemspec"))
    written = described_class.files.keys.map { _1.delete_prefix("#{Support::ROOT}/") }

    expect(gem.files).to include(*written)
  end
end

RSpec.describe DSPyRb::Wire::Manifest, "its shapes" do
  it "holds every shape either side's lines hold, each key with whether it is required" do
    shapes = described_class.to_h["shapes"]

    expect(shapes.keys).to include("Field", "LM", "DummyLM", "Call", "Usage", "Failure")
    expect(shapes["CallRequest"].transform_values { _1["required"] }).to eq(
      "id" => true,
      "kind" => true,
      "program" => true,
      "component" => false,
      "lm" => false,
      "adapter" => false,
      "inputs" => true,
      "typed" => false,
      "within" => false,
      "gated" => false,
      "call_lm" => false,
      "call_config" => false,
      "listeners" => false
    )
  end
end

RSpec.describe DSPyRb::Wire::Manifest, "its unions" do
  it "names each side's lines, and the unions Python's code names" do
    data = described_class.to_h
    asked = %w[hello describe describe_tool describe_lm call evaluate measure generate compile save_state load_state]

    expect(data["from_ruby"]["shapes"].keys).to eq([*asked, "load", "permute", "make", "returned", "raised", "cancel"])
    expect(data["from_python"]["shapes"].keys)
      .to include("progress", "generated", "tool", "metric", "program", "next", "gate")
    expect(data["groups"]).to include("Callback" => %w[ToolCall MetricCall ProgramCall NextCall GateCall])
    expect(data["groups"]["Pooled"])
      .to eq(%w[CallRequest Evaluate Measure Generate Compile SaveState LoadState Load Make])
    expect(data.dig("shapes", "Returned", "value", "value")).to eq("type" => "value")
  end

  it "renders a union on one line, else on a line of its own, else one member a line, each if it fits, as ruff does" do
    spoken = %w[Hello Describe DescribeTool CallRequest Evaluate Measure Generate Load Permute Returned Raised]
    rendered = DSPyRb::Wire::PythonViews.render(described_class.to_h)
    grouped = DSPyRb::Wire::PythonViews.render(described_class.to_h.merge("groups" => { "Spoken" => spoken }))

    expect(rendered).to include("type Callback = ToolCall | MetricCall | ProgramCall | NextCall | GateCall\n")
    expect(grouped).to include("type Spoken = (\n    #{spoken.join(" | ")}\n)\n")
    expect(rendered).to include("type FromRuby = (\n    Hello\n    | Describe\n")
    expect([rendered, grouped].flat_map(&:lines).map { _1.chomp.size }.max).to be <= 120
  end
end

RSpec.describe DSPyRb::Wire::Manifest, "its fields too long for a line" do
  it "renders a Literal one value a line, as ruff does" do
    rendered = DSPyRb::Wire::PythonViews.render(described_class.to_h)

    expect(rendered).to include("    name: Literal[\n        \"answer_exact_match\",\n")
    expect(rendered).to include("        \"math_metric\",\n    ]\n")
    expect(rendered).to include('    name: Literal["hot_pot_qa", "gsm8k", "math", "colors"]')
  end

  it "renders a union one member a line, as ruff does" do
    expect(DSPyRb::Wire::PythonViews.render(described_class.to_h))
      .to include("    compiling: (\n        LabeledFewShotCompile\n        | BootstrapFewShotCompile\n")
  end
end

RSpec.describe DSPyRb::Wire::Manifest, "its tuples" do
  it "gives Python the replies that carry counts, as their keys say, as a tuple it checks a reply against" do
    counted = %w[Completed Evaluated Measured Generated Compiled Loaded Failed Cancelled Unfit]

    expect(described_class.to_h["tuples"]).to include("COUNTED" => counted)
    expect(DSPyRb::Wire::PythonViews.render(described_class.to_h))
      .to include("COUNTED: Final = (#{counted.join(", ")})\n")
  end

  it "gives Python the requests that may call a model, as a union and as a tuple it checks a request against" do
    called = %w[CallRequest Evaluate Measure Generate Compile]

    data = described_class.to_h

    expect([data["groups"]["Called"], data["tuples"]["CALLED"]]).to eq([called, called])
    expect(DSPyRb::Wire::PythonViews.render(described_class.to_h))
      .to include("CALLED: Final = (#{called.join(", ")})\n")
  end
end

RSpec.describe DSPyRb::Wire::Manifest, "its annotation words" do
  it "gives Python every word an annotation is written in, for a type of each kind" do
    types = DSPyRb::Types
    written = [*types::ANNOTATIONS.keys, types::List[types::Dict[String, types::Optional[Integer]]]]
    words = written.flat_map { types.annotation(_1, "Triage.output").scan(/[^\[\], ]+/) }

    expect(words).to all(match(/\A(?:#{described_class::CONSTANTS["annotation_words"]})\z/))
  end
end

RSpec.describe DSPyRb::Wire::Manifest, "its constraints" do
  def value(shape, key)
    described_class.to_h["shapes"].fetch(shape).fetch(key).fetch("value")
  end

  it "carries each struct's constraints, so Python's reader refuses what Ruby's would" do
    expect(value("Call", "model")).to eq("type" => "string", "constraints" => { "min_size" => 1 })
    expect(value("Completed", "id")).to eq("type" => "integer", "constraints" => { "gteq" => 1 })
    expect(value("Usage", "prompt_tokens")).to eq("type" => "integer", "constraints" => { "gteq" => 0 })
    expect(value("Message", "text")).to eq("type" => "string")
    expect(value("Field", "custom_types")["keys"])
      .to eq("type" => "string", "constraints" => { "format" => "Decision_[0-9a-f]{64}" })
  end

  it "refuses a constraint it cannot write, rather than dropping it" do
    odd = DSPyRb::Wire::Types::Strict::String.constrained(max_size: 3)

    expect { DSPyRb::Wire::Descriptor.of(odd) }.to raise_error(KeyError, /max_size/)
  end
end

RSpec.describe DSPyRb::Wire::Manifest, "its maps and unions of unions" do
  def value(shape, key)
    described_class.to_h["shapes"].fetch(shape).fetch(key).fetch("value")
  end

  it "carries a map's key and value types, so Python's reader checks each value as Ruby's would" do
    values = { "type" => "values" }

    expect(value("DummyLM", "answers")).to eq(
      "type" => "union",
      "of" => [
        { "type" => "array", "items" => values },
        { "type" => "map", "keys" => { "type" => "string" }, "values" => values }
      ]
    )
    expect(DSPyRb::Wire::PythonViews.render(described_class.to_h))
      .to include("    answers: list[Values] | dict[str, Values]\n")
  end

  it "lists a union of unions' forms once each, in one list, as the views write them" do
    shapes = %w[LM DummyLM].map { { "type" => "shape", "name" => _1 } }

    expect(value("Generate", "lm")).to eq("type" => "union", "of" => shapes)
  end
end
