# frozen_string_literal: true

RSpec.describe DSPyRb::Types, "as annotations" do
  def annotation(type)
    described_class.annotation(type, "TriageTicket.input")
  end

  it "writes each field type as the Python annotation DSPy's parser reads" do
    expect(annotation(String)).to eq("str")
    expect(annotation(described_class::Boolean)).to eq("bool")
    list = described_class::List[described_class::Optional[Integer]]

    expect(annotation(list)).to eq("list[Optional[int]]")
    expect(annotation(described_class::Dict[String, Float])).to eq("dict[str, float]")
    expect(annotation(described_class::List[described_class::File])).to eq("list[dspy.File]")
    expect([described_class::Image, described_class::Audio].map { annotation(_1) }).to eq(%w[dspy.Image dspy.Audio])
    expect(annotation(described_class::Noul)).to eq("dspy.experimental.Noul")
  end

  it "refuses a type outside its vocabulary, naming the vocabulary and the declaration, a type within one too" do
    vocabulary = "TriageTicket.input takes a type that is String, Integer, Float, Types::Boolean, Types::History, " \
                 "Types::Image, Types::Audio, Types::File, Types::Noul, a Types::Noul[...], Types::Score[...] or " \
                 "Types::Choice[...], a Types::Record class, or a List, Dict, Optional or Literal of those"

    expect { annotation(Hash) }.to raise_error(DSPyRb::Error, "#{vocabulary}, not Hash")
    expect { annotation(described_class::List[{}]) }.to raise_error(DSPyRb::Error, "#{vocabulary}, not a Hash")
    expect { annotation(described_class::Score) }.to raise_error(DSPyRb::Error, /not DSPyRb::Values::Score\z/)
  end
end

RSpec.describe DSPyRb::Types, "writing a declared type" do
  def written(type)
    described_class.written(type, "Triage.output").values_at(:type, :custom_types)
  end

  it "names it in the annotation by its data's digest, the data bound to the name for DSPy to make it from" do
    steps = described_class::Literal["escalate -> on-call", -1]
    name = "Decision_#{Digest::SHA256.hexdigest('["Literal",["escalate -> on-call",-1]]')}"

    expect(written(described_class::List[steps]))
      .to eq(["list[#{name}]", { name => { kind: "Literal", options: ["escalate -> on-call", -1] } }])
    expect(written(String)).to eq(["str", nil])
  end

  it "gives equal declarations one name, a Noul's pairs in either order, and keeps a description's key order" do
    urgent = described_class::Noul[false => "Usable", true => { "what" => "Blocked", "examples" => ["login"] }]
    major = described_class::Score["Minor", { "what" => "Major", "examples" => ["login"] }]
    reordered = described_class::Score["Minor", { "examples" => ["login"], "what" => "Major" }]
    dict = described_class::Dict[String, urgent]

    expect(urgent.options).to eq([[true, { "what" => "Blocked", "examples" => ["login"] }], [false, "Usable"]])
    expect(written(urgent)).to eq(written(described_class::Noul[urgent.options]))
    expect([reordered == major, written(reordered).first == written(major).first]).to eq([true, false])
    expect(written(dict)).to eq(["dict[str, #{written(urgent).first}]", written(urgent).last])
  end
end

RSpec.describe DSPyRb::Types, "writing a record" do
  it "refuses one that holds itself, at any depth, or media, or is not a named subclass of the base" do
    node = stub_const("Node", Class.new(described_class::Record))
    snap = stub_const("Snap", Class.new(described_class::Record) { field :photo, DSPyRb::Types::Image })

    node.field(:next_node, described_class::Optional[described_class::List[node]])

    expect { described_class.written(node, "Graph.output") }.to raise_error(DSPyRb::Error, /Node holds itself/)
    expect { described_class.written(snap, "Graph.output") }.to raise_error(DSPyRb::Error, /takes no Image, Audio/)

    [Class.new(described_class::Record), described_class::Record].each do |type|
      expect { described_class.written(type, "Graph.output") }.to raise_error(DSPyRb::Error, /takes a named subclass/)
    end
  end
end

RSpec.describe DSPyRb::Types, "a Literal" do
  it "refuses one of anything but Strings and Integers, or of nothing, as it is built, naming a value's index alone" do
    expect { described_class::Literal["bug", :other] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Types::Literal cannot take values[1] as given")

    expect { described_class::Literal[] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Types::Literal needs at least one value")

    expect { DSPyRb::Values::Literal.new(values: []) }.to raise_error(DSPyRb::Error, /\ADSPyRb::Types::Literal needs/)
  end
end

RSpec.describe DSPyRb::Types, "Boolean" do
  it "matches true and false, as every other field type answers membership" do
    expect([true, false, nil, "true", 1].grep(described_class::Boolean)).to eq([true, false])
  end
end
