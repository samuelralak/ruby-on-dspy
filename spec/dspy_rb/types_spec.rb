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
    expect(
      annotation(
        described_class::Literal["bug",
                                 "other",
                                 -1]
      )
    ).to eq('Literal["bug", "other", -1]')
  end

  it "refuses a type outside its vocabulary, naming the vocabulary and the declaration, a type within one too" do
    vocabulary = "TriageTicket.input takes a type that is String, Integer, Float, Types::Boolean, or a List, Dict, " \
                 "Optional or Literal of those"

    expect { annotation(Hash) }.to raise_error(DSPyRb::Error, "#{vocabulary}, not Hash")
    expect { annotation(described_class::List[{}]) }.to raise_error(DSPyRb::Error, "#{vocabulary}, not a Hash")
  end
end

RSpec.describe DSPyRb::Types, "a Literal" do
  it "refuses one of anything but Strings and Integers, or of nothing, as it is built, naming a value's place alone" do
    expect { described_class::Literal["bug", :other] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Types::Literal cannot take its second value as given")

    places = [10, 21, 111].map do |before|
      described_class::Literal[*1..before, 1.5]
    rescue DSPyRb::Error => e
      e.message[/its (\S+) value/, 1]
    end

    expect(places).to eq(%w[11th 22nd 112th])

    expect { described_class::Literal[] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Types::Literal needs at least one value")

    expect { DSPyRb::Values::Literal.new(values: []) }.to raise_error(DSPyRb::Error, /\ADSPyRb::Types::Literal needs/)
  end
end
