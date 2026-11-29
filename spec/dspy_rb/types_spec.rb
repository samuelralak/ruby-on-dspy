# frozen_string_literal: true

RSpec.describe DSPyRb::Types do
  it "writes each field type as the Python annotation DSPy's parser reads" do
    expect(described_class.annotation(String)).to eq("str")
    expect(described_class.annotation(described_class::Boolean)).to eq("bool")
    list = described_class::List[described_class::Optional[Integer]]

    expect(described_class.annotation(list)).to eq("list[Optional[int]]")
    expect(described_class.annotation(described_class::Dict[String, Float])).to eq("dict[str, float]")
    expect(
      described_class.annotation(
        described_class::Literal["bug",
                                 "other",
                                 -1]
      )
    ).to eq('Literal["bug", "other", -1]')
  end

  it "refuses a Literal of anything but Strings and Integers, or of nothing, as it is built" do
    expect { described_class::Literal[:bug] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Types::Literal cannot take values[0] as given")

    expect { described_class::Literal[] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Types::Literal cannot take values as given")
  end

  it "refuses a type outside its vocabulary, naming the vocabulary" do
    expect { described_class.annotation(Hash) }.to raise_error(ArgumentError, /String, Integer, Float, Types::Boolean/)
  end
end
