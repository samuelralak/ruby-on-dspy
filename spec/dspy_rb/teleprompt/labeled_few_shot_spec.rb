# frozen_string_literal: true

RSpec.describe DSPyRb::LabeledFewShot, "compiling, by DSPy", :one_python do
  let(:trainset) do
    5.times.map { DSPyRb::Example[question: "Question #{_1}?", answer: "Answer #{_1}"].with_inputs(:question) }
  end

  def asked(compiled)
    compiled.demos.transform_values { |demos| demos.map { _1[:question] } }
  end

  it "draws k demos for each predictor in turn as DSPy does, from one Random(0), unless told to take the first k" do
    drawn = described_class[k: 2].compile(Support::Programs::Querying.new, trainset:)
    first = described_class[k: 2].compile(Support::Programs::Querying.new, trainset:, sample: false)

    expect(asked(drawn).values).to eq([["Question 3?", "Question 4?"], ["Question 0?", "Question 2?"]])
    expect(asked(first).values).to eq([["Question 0?", "Question 1?"]] * 2)
  end

  it "keeps each demo whole, its input keys included, one DSPy reserves for a call too, and takes DSPy's 16" do
    rows = [*trainset, DSPyRb::Example[question: "Reserved?", lm: "x", answer: "y"].with_inputs(:lm, :question)]
    compiled = described_class[].compile(DSPyRb::Predict["question -> answer"], trainset: rows)

    expect(compiled.demos.sort_by { _1[:question] }).to eq(rows.sort_by { _1[:question] })
    expect(compiled.demos.map(&:input_keys).uniq).to contain_exactly([:question], %i[lm question])
  end
end
