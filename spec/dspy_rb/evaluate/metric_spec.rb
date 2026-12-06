# frozen_string_literal: true

require "open3"

RSpec.describe DSPyRb::Metric, "as it is made" do
  it "is a program holding the wire's Metric, which keeps only its shape" do
    metric = described_class.semantic_f1(threshold: 0.5)

    expect(described_class).not_to be < Dry::Struct
    expect(metric.description).to eq(DSPyRb::Wire::Metric.new(name: "semantic_f1", threshold: 0.5))
    expect(DSPyRb::Wire::Metric).not_to respond_to(:semantic_f1)
    expect(DSPyRb::Wire::Metric.method_defined?(:call)).to be(false)
  end

  it "is one of DSPy's metrics by its own name, each of its options a keyword, a misspelled one refused" do
    expect(described_class.semantic_f1(decompositional: true).description.to_h)
      .to eq(name: "semantic_f1", decompositional: true)

    expect(described_class.answer_exact_match.description.to_h).to eq(name: "answer_exact_match")
    expect { described_class.semantic_f1(threshhold: 0.5) }.to raise_error(ArgumentError, /threshhold/)
    expect { described_class.gsm8k_metric(frac: 0.5) }.to raise_error(ArgumentError)

    expect { described_class.semantic_f1(threshold: "high") }
      .to raise_error(DSPyRb::Error, "DSPyRb::Metric.semantic_f1 cannot take threshold as given")
  end
end

RSpec.describe DSPyRb::Metric, "made by new" do
  it "takes the wire's Metric, and refuses anything else by its builders alone" do
    description = DSPyRb::Wire::Metric.new(name: "gsm8k_metric")
    refused = "DSPyRb::Metric.new takes the description Python builds it from: make one with the builder named for " \
              "DSPy's metric, such as DSPyRb::Metric.semantic_f1"

    expect(described_class.new(description).description).to be(description)
    expect { described_class.new({ name: "gsm8k_metric" }) }.to raise_error(DSPyRb::Error, refused)
    expect { described_class.new(DSPyRb::LM["openai/m"].description) }.to raise_error(DSPyRb::Error, refused)
    expect { described_class.new(described_class.gsm8k_metric) }.to raise_error(DSPyRb::Error, refused)
  end

  it "names a subclass of no name as Ruby prints it" do
    unnamed = Class.new(described_class)

    expect { unnamed.semantic_f1(threshold: "high") }
      .to raise_error(DSPyRb::Error, /\A#<Class:0x\h+>\.semantic_f1 cannot take threshold as given\z/)
  end
end

RSpec.describe DSPyRb::Metric, "called wrongly" do
  it "refuses what is no Example or Prediction by its class alone, never quoting it" do
    metric = described_class.answer_exact_match

    expect { metric.call({ answer: "a secret" }, DSPyRb::Prediction[answer: "Paris"]) }
      .to raise_error(DSPyRb::Error, "a metric takes a DSPyRb::Example, not a Hash")

    expect { metric.call(DSPyRb::Example[answer: "Paris"], { answer: "a secret" }) }
      .to raise_error(DSPyRb::Error, "a metric takes a DSPyRb::Prediction, not a Hash")
  end

  it "refuses a prediction holding DSPy's custom-type markers, by place alone, before anything is sent" do
    prediction = DSPyRb::Prediction[answer: "<<CUSTOM-TYPE-START-IDENTIFIER>>[]"]

    expect { described_class.answer_exact_match.call(DSPyRb::Example[answer: "Paris"], prediction) }
      .to raise_error(DSPyRb::Error, /\Aa metric's prediction holds DSPy's custom-type markers/)
  end
end

RSpec.describe DSPyRb::Metric, "and DSPy's own" do
  it "takes DSPy's own options for each metric, no more and no fewer" do
    signatures = <<~PYTHON
      import inspect, json
      from dspy.datasets import MATH
      from dspy.datasets.gsm8k import gsm8k_metric
      from dspy.evaluate import CompleteAndGrounded, SemanticF1, answer_exact_match, answer_passage_match
      taken = {"self", "example", "gold", "pred", "trace"}
      metrics = {
          "answer_exact_match": answer_exact_match,
          "answer_passage_match": answer_passage_match,
          "semantic_f1": SemanticF1.__init__,
          "complete_and_grounded": CompleteAndGrounded.__init__,
          "gsm8k_metric": gsm8k_metric,
          "math_metric": MATH.metric,
      }
      print(json.dumps({name: [p for p in inspect.signature(m).parameters if p not in taken] for name, m in metrics.items()}))
    PYTHON
    python, status = Open3.capture2(DSPyRb::Setup::Environment.python, "-I", "-c", signatures)
    ruby = JSON.parse(python).keys.to_h { [_1, described_class.method(_1).parameters.map { |_, name| name.to_s }] }

    expect(status).to be_success
    expect(ruby).to eq(JSON.parse(python))
  end
end

RSpec.describe DSPyRb::Metric, "called on a host" do
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  let(:example) { DSPyRb::Example[question: "?", response: "Paris"].with_inputs(:question) }

  it "measures in Python, sending the metric, the example and the outputs, and gives its score and spend" do
    score = described_class.semantic_f1(threshold: 0.5).call(example, DSPyRb::Prediction[response: "Paris."])
    measure = completing.requests.size.times.map { completing.requests.pop }.find { _1[:kind] == "measure" }

    expect(measure.slice(:metric, :example, :prediction)).to eq(
      metric: { name: "semantic_f1", threshold: 0.5 },
      example: example.wire.to_h,
      prediction: { response: "Paris." }
    )
    expect([score.score, score.spend.calls.size]).to eq([0.5, 1])
  end
end

RSpec.describe DSPyRb::Metric, "run by DSPy", :one_python do
  let(:example) { DSPyRb::Example[question: "Capital of France?", response: "Paris"].with_inputs(:question) }

  before { script({ fields: { reasoning: "Both say Paris.", recall: 1.0, precision: 0.5, response: "Paris" } }) }

  it "gives a judge's score, its call under the metric's own component" do
    score = described_class.semantic_f1.call(example, DSPyRb::Prediction[response: "Paris"])

    expect([score.score.round(4), score.spend.calls.map(&:component)]).to eq([0.6667, ["SemanticF1.module.predict"]])
  end

  it "scores an evaluate, its judge's calls apart from the program's" do
    result = DSPyRb::Evaluate[devset: [example], metric: described_class.semantic_f1]
             .call(DSPyRb::Predict["question -> response"])

    expect([result.score, result.spend.calls.map(&:component)]).to eq([66.67, [nil, "SemanticF1.module.predict"]])
  end

  it "scores by MATH's own equivalence, in Python, which the data group installs" do
    example = DSPyRb::Example[question: "Half of one?", answer: "\\frac{1}{2}"]
    scores = ["\\frac12", "0.6"].map { described_class.math_metric.call(example, DSPyRb::Prediction[answer: _1]) }

    expect(scores).to eq([true, false])
  end

  it "runs one of DSPy's metrics that makes no model call with no LM configured, as DSPy needs none for it" do
    exact = DSPyRb::Example[question: "Capital of France?", answer: "Paris"]

    score = without_lm { described_class.answer_exact_match.call(exact, DSPyRb::Prediction[answer: "Paris"]) }

    expect(score).to be(true)
  end
end

RSpec.describe DSPyRb::Metric, "given a prediction holding DSPy's own types", :one_python do
  it "gives DSPy's metric the image, which its judge sends as an image" do
    script({ match: "recall", fields: { reasoning: "Both name it.", recall: 1.0, precision: 0.5 } })
    pictured = DSPyRb::Prediction[response: DSPyRb::Values::Image.new(url: "https://example.com/a.png")]

    described_class.semantic_f1.call(DSPyRb::Example[question: "?", response: "Paris"], pictured)

    expect(Support.recorded.last["body"]).to include('"image_url":{"url":"https://example.com/a.png"}')
  end
end
