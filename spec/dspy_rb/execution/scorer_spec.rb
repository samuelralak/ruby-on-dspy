# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Scorer, "describing a metric" do
  def top5_recall(example, trace = nil, *rest, strict:, **, &); end

  let(:anonymous) { Class.new { define_method(:call) { |example, prediction| [example, prediction] } }.new }

  it "names each Ruby metric as Python names its counterpart, an object of a class with no name by that class" do
    names = [method(:top5_recall), ->(*) { 1 }, anonymous].map { described_class.new(_1).description.ruby }

    expect(names).to eq(["top5_recall", "<lambda>", anonymous.class.inspect])
  end

  it "gives its parameters as Ruby reports them, in Python's order, a block's left out, a proc taking any number" do
    metrics = [method(:top5_recall), ->(example, trace = nil, prediction) {}, proc { |example, prediction| }, anonymous]

    described = metrics.map do |metric|
      described_class.new(metric).description.parameters.map { "#{_1.kind} #{_1.name}".strip }.join(", ")
    end

    expect(described).to eq(
      [
        "req example, opt trace, rest rest, keyreq strict, keyrest **",
        "req example, req prediction, opt trace",
        "opt example, opt prediction, rest",
        "req example, req prediction"
      ]
    )
  end
end

RSpec.describe DSPyRb::Execution::Scorer, "calling a Ruby metric back" do
  let(:example) { { record: { question: "?", answer: "Paris" }, input_keys: ["question"] } }

  let(:step) { { predictor: "answer.predict", inputs: { question: "?" }, outputs: { answer: "Paris" } } }

  def scored(**given)
    seen = []
    metric = ->(*arguments) { seen << arguments }

    described_class.new(metric).call(DSPyRb::Wire::MetricCall.new(id: 1, request: 2, example:, **given))
    seen.first
  end

  it "passes what DSPy did: the example, the prediction, then the trace as [name, in, out] steps, None as nil" do
    paris = DSPyRb::Prediction[answer: "Paris"]
    passed = [DSPyRb::Example[question: "?", answer: "Paris"].with_inputs(:question), paris]

    expect(scored(given: 2, prediction: { answer: "Paris" }, trace: [step])).to eq(passed)
    expect(scored(given: 3, prediction: { answer: "Paris" }, trace: [step]))
      .to eq([*passed, [["answer.predict", { question: "?" }, paris]]])
    expect(scored(given: 3).drop(1)).to eq([nil, nil])
  end

  it "holds DSPy's own types in each step of the trace again, where typed names them" do
    photo = DSPyRb::Values::Image.new(url: "https://example.com/a.png")
    typed = [{ path: %w[inputs photo], type: "Image" }, { path: %w[outputs seen], type: "Image" }]
    pictured = step.merge(inputs: { photo: photo.to_h }, outputs: { seen: photo.to_h }, typed:)

    expect(scored(given: 3, trace: [pictured]).last)
      .to eq([["answer.predict", { photo: }, DSPyRb::Prediction[seen: photo]]])
  end
end
