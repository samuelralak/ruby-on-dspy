# frozen_string_literal: true

RSpec.describe DSPyRb::EvaluationResult do
  let(:example) { DSPyRb::Example[question: "?", answer: "Paris"] }

  # A result over two rows, the second scored by a Prediction the metric gave.
  def result(score)
    rows = [
      [example, DSPyRb::Prediction[answer: "Paris"], { "detail" => +"exact" }],
      [example, DSPyRb::Prediction[answer: "Rome"], score]
    ]

    described_class.new(score: 50.0, results: rows, spend: DSPyRb::Spend.new)
  end

  it "is frozen through, its rows and their scores, however it is made, a metric's own Prediction kept as given" do
    feedback = DSPyRb::Prediction[score: 0.5, feedback: "half"]
    results = result(feedback).results

    expect { results << [] }.to raise_error(FrozenError)
    expect { results.first << 1 }.to raise_error(FrozenError)
    expect { results.first.last["detail"] << "!" }.to raise_error(FrozenError)
    expect(results.last.last).to equal(feedback)
  end

  it "refuses rows that are not an example, a prediction and a score, quoting none of what was given" do
    expect { described_class.new(score: 0, results: [[example, "a secret", 1]], spend: DSPyRb::Spend.new) }
      .to raise_error(DSPyRb::Error, "results come as [DSPyRb::Example, DSPyRb::Prediction, score]: item 0 is not one")

    expect { described_class.new(score: 0, results: "a secret", spend: DSPyRb::Spend.new) }
      .to raise_error(DSPyRb::Error, "results come as an Array, not a String")
  end
end
