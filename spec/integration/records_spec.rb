# frozen_string_literal: true

RSpec.describe "Records in an evaluate" do
  let(:lm) { DSPyRb::DummyLM[{ "Ana" => { clean: Support::Records::CLEAN }, "Bo" => { clean: Support::Records::CLEAN } }] }

  let(:contact) { Support::Records::Contact }

  it "gives a metric and Evaluate's rows a record where DSPy holds a model, and a Hash where it holds a dict" do
    seen = Queue.new

    metric = lambda do |example, prediction, _trace = nil|
      seen << [example.clean.class, prediction.clean.class]
      example.clean == prediction.clean ? 1.0 : 0.0
    end

    result = DSPyRb.context(lm:) do
      DSPyRb::Evaluate[devset: Support::Records.devset, metric:].call(DSPyRb::Predict[Support::Records::Normalize])
    end

    expect(Array.new(seen.size) { seen.pop }).to contain_exactly([contact, contact], [Hash, contact])
    expect(result.results.map { |example, prediction, score| [example.contact.class, prediction.clean.class, score] })
      .to eq([[contact, contact, 1.0], [Hash, contact, 0.0]])
  end
end
