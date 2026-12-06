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
    expect(
      annotation(
        described_class::Literal["bug",
                                 "other",
                                 -1]
      )
    ).to eq('Literal["bug", "other", -1]')
  end

  it "refuses a type outside its vocabulary, naming the vocabulary and the declaration, a type within one too" do
    vocabulary = "TriageTicket.input takes a type that is String, Integer, Float, Types::Boolean, Types::History, " \
                 "Types::Image, Types::Audio, Types::File, or a List, Dict, Optional or Literal of those"

    expect { annotation(Hash) }.to raise_error(DSPyRb::Error, "#{vocabulary}, not Hash")
    expect { annotation(described_class::List[{}]) }.to raise_error(DSPyRb::Error, "#{vocabulary}, not a Hash")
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
