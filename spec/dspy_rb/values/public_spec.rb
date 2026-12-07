# frozen_string_literal: true

require "pp"

RSpec.describe DSPyRb::Values::Public do
  it "prints each value by the name the gem gives it at its top, however printed, its class's own name kept" do
    values = [
      DSPyRb::Spend.new,
      DSPyRb::Prediction[answer: "4"],
      DSPyRb::Noul.new(confidence: 0.9, value: true),
      DSPyRb::Score.new(confidence: 0.5, value: 1.0),
      DSPyRb::Choice.new(confidence: 0.6, value: "billing"),
      DSPyRb::Example[question: "?"],
      DSPyRb::EvaluationResult.new(score: 0, results: [], spend: DSPyRb::Spend.new)
    ]
    shown = [
      "#<DSPyRb::Spend calls=[] unrecorded=0 running=0>",
      "#<DSPyRb::Prediction values={answer: \"4\"} spend=#<DSPyRb::Spend calls=[] unrecorded=0 running=0> " \
      "completions=nil>",
      "#<DSPyRb::Noul confidence=0.9 value=true probability=nil>",
      "#<DSPyRb::Score confidence=0.5 value=1.0 probabilities=nil level=nil>",
      "#<DSPyRb::Choice confidence=0.6 value=\"billing\" probabilities=nil>",
      "#<DSPyRb::Example record={question: \"?\"} input_keys=nil>",
      "#<DSPyRb::EvaluationResult score=0 results=[] spend=#<DSPyRb::Spend calls=[] unrecorded=0 running=0>>"
    ]

    expect(values.map(&:inspect)).to eq(shown)
    expect(values.map(&:pretty_inspect)).to eq(shown.map { "#{_1}\n" })
    expect(values.map { _1.class.name }).to all(start_with("DSPyRb::Values::"))
  end
end

RSpec.describe DSPyRb::Values::Public, "beside what a value holds" do
  it "renames only the value itself, never text it holds, a subclass's included" do
    held = Class.new(DSPyRb::Prediction)[answer: "DSPyRb::Values::Spend"]

    expect(held.inspect).to include('{answer: "DSPyRb::Values::Spend"}')
  end
end

RSpec.describe DSPyRb::Values::Public, "for each struct the gem names at its top" do
  it "is included in every one" do
    named = DSPyRb.constants.map { DSPyRb.const_get(_1) }.select { _1.is_a?(Class) && _1 < Dry::Struct }
    values = named.select { _1.name.start_with?("DSPyRb::Values::") }

    expect(values).to include(DSPyRb::Prediction, DSPyRb::Spend)
    expect(values.reject { _1 < described_class }).to eq([])
  end
end
