# frozen_string_literal: true

require "pp"
require "yaml"

RSpec.describe DSPyRb::Wire::Structure do
  it "keeps no hash from the process a struct was dumped in, a value's or a message's" do
    spend = DSPyRb::Spend.new(calls: [DSPyRb::Call.new(Support.model_call({}))])
    result = DSPyRb::EvaluationResult.new(score: 1, results: [], spend:).tap(&:hash)
    loaded = [Marshal.load(Marshal.dump(result)), YAML.unsafe_load(YAML.dump(result))]

    expect([*loaded, *loaded.map { _1.spend.calls.first }].map(&:instance_variables)).to all(eq([:@attributes]))
  end

  it "shows each struct by a name that reaches it, the one the gem gives it at its top or under Types first" do
    structs = ObjectSpace.each_object(Class).select { _1 < described_class && _1.name&.start_with?("DSPyRb::") }
    named = [DSPyRb, DSPyRb::Types].flat_map { |space| space.constants.map { space.const_get(_1) } } & structs

    expect(structs.map { Object.const_get(_1.shown_name) }).to eq(structs)
    expect(named.map(&:shown_name)).to all(match(/\ADSPyRb::(Types::)?\w+\z/))
  end
end

RSpec.describe DSPyRb::Wire::Structure, "printed" do
  let(:pending) { DSPyRb::PendingCall.new(id: "p", model: "m", messages: [], settings: {}, n: 1) }

  it "shows a value by its public name, however printed, a nested one's too, and a message's own by the wire's" do
    values = [
      DSPyRb::Prediction[answer: "4"],
      DSPyRb::Example[question: "?"],
      DSPyRb::EvaluationResult.new(score: 0, results: [], spend: DSPyRb::Spend.new(calls: [pending.unsent])),
      DSPyRb::Types::List[String]
    ]
    shown = [
      "#<DSPyRb::Prediction values={answer: \"4\"} spend=#<DSPyRb::Spend calls=[] unrecorded=0 running=0> " \
      "completions=nil>",
      "#<DSPyRb::Example record={question: \"?\"} input_keys=nil>",
      "#<DSPyRb::EvaluationResult score=0 results=[] spend=#<DSPyRb::Spend calls=[#<DSPyRb::Call id=\"p\" ",
      "#<DSPyRb::Types::List of=String>"
    ]

    expect(values.map(&:inspect).zip(shown)).to all(satisfy { |printed, start| printed.start_with?(start) })
    expect(values.map(&:pretty_inspect)).to eq(values.map { "#{_1.inspect}\n" })
    expect(pending.inspect).to include(" settings=#<DSPyRb::Wire::Settings ")
  end

  it "shows a value's own text whole and a subclass by its own name, and hides key-like text in a message" do
    held = Class.new(DSPyRb::Prediction)[order: "550e8400-e29b-41d4-a716-446655440000"]
    call = pending.unsent.new(messages: [{ role: "assistant", text: "sk-live-abcd1234efgh" }])

    expect(held.inspect).to start_with("#<#<Class:").and include("550e8400-e29b-41d4-a716-446655440000")
    expect(call.inspect).to include("[hidden]").and exclude("sk-live")
  end
end
