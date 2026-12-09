# frozen_string_literal: true

# Each record made anew under its name, as a code reload makes an app's class again: Contact holds Address in a List.
RSpec.describe "A program built before its record changed", :one_python, :quiet do
  let(:fresh) { DSPyRb::Predict["question -> answer"] }

  let(:student) { DSPyRb::Predict["contact -> clean"] }

  let(:bootstrap) { DSPyRb::BootstrapFewShot[metric: ->(*) { true }] }

  let(:listened) { [DSPyRb::StreamListener["clean"]] }

  before { script }

  {
    "a call" => ->(old) { old.call(contact: "Ana") },
    "a Module's call" => ->(old) { Support::Programs::Holding.new(fresh, old, old).call(question: "Ana") },
    "an evaluate" => ->(old) { DSPyRb::Evaluate[devset: Support::Records::DEVSET, metric: ->(*) { 1.0 }].call(old) },
    "a compile's teacher" => ->(old) { bootstrap.compile(student, trainset: Support::Records::DEVSET, teacher: old) },
    "a stream" => ->(old) { DSPyRb.streamify(old, stream_listeners: listened).call(contact: "Ana") { nil } }
  }.each do |run, ran|
    it "refuses #{run} once a record its record holds changed, naming that record, before any model call" do
      old = DSPyRb::Predict[Support::Records::Normalize]

      stub_const("Support::Records::Address", Class.new(DSPyRb::Types::Record))

      expect { instance_exec(old, &ran) }.to raise_error(DSPyRb::Error, /Address's fields changed: build the predictor/)
      expect(recorded).to eq([])
    end
  end

  it "refuses a ReAct's call once its tool's record changed, naming it, before any model call" do
    agent = DSPyRb::ReAct["question -> answer", tools: [Support::Records::QuoteFare.new]]

    stub_const("Support::Records::FlightDate", Class.new(DSPyRb::Types::Record))

    expect { agent.call(question: "Fare?") }.to raise_error(DSPyRb::Error, /built before Support::Records::FlightDate's/)
    expect(recorded).to eq([])
  end
end
