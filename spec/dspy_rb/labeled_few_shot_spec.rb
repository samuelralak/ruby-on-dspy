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

    expect(asked(drawn)).to eq(
      "query" => ["Question 3?", "Question 4?"],
      "answer.predict" => ["Question 0?", "Question 2?"]
    )
    expect(asked(first).values).to eq([["Question 0?", "Question 1?"]] * 2)
  end

  it "keeps each demo whole, its input keys included, and takes DSPy's default of 16" do
    compiled = described_class[].compile(DSPyRb::Predict["question -> answer"], trainset:)

    expect(compiled.demos.sort_by { _1[:question] }).to eq(trainset)
    expect(compiled.demos.map(&:input_keys).uniq).to eq([[:question]])
  end
end

RSpec.describe DSPyRb::LabeledFewShot, "as it is made" do
  it "declares DSPy's own options, for itself and for its compile, no more and no fewer" do
    signatures = <<~PYTHON
      import inspect, json, dspy
      def names(method):
          return [n for n, p in inspect.signature(method).parameters.items() if n != "self"]
      print(json.dumps([names(dspy.LabeledFewShot.__init__), names(dspy.LabeledFewShot.compile)]))
    PYTHON
    python, status = Open3.capture2(DSPyRb::Setup::Environment.python, "-I", "-c", signatures)
    made = DSPyRb::Wire::LabeledFewShotOptions.attribute_names - [:name]
    compiled = [*described_class.instance_method(:compile).parameters.first(2).map(&:last)]

    expect(status).to be_success
    compiled += DSPyRb::Wire::LabeledFewShotCompile.attribute_names

    expect([made, compiled].map { _1.map(&:to_s) }).to eq(JSON.parse(python))
  end

  it "refuses a misspelled option, a k of no Integer, or an option its compile does not take, naming each" do
    student = DSPyRb::Predict["question -> answer"]

    expect { described_class[kk: 2] }.to raise_error(DSPyRb::Error, "DSPyRb::LabeledFewShot takes no kk")
    expect { described_class[k: nil] }.to raise_error(DSPyRb::Error, "DSPyRb::LabeledFewShot cannot take k as given")

    expect { described_class[].compile(student, trainset: [], valset: []) }
      .to raise_error(DSPyRb::Error, "DSPyRb::LabeledFewShot#compile takes no valset")
  end
end
