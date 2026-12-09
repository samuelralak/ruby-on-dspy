# frozen_string_literal: true

RSpec.shared_context "with a record defined from its file" do
  let(:refusal) { /can't run a predictor built before Support::Reloaded::Card's fields changed: build the predictor/ }

  before do
    stub_const("Support::Reloaded", Module.new)
    define("field :name, String")
    script({ match: "", fields: { card: { name: "Ana" } } })
  end

  # Card defined again from its file once its constant is removed, as a code reload loads an app's file.
  def define(fields)
    Support::Reloaded.send(:remove_const, :Card) if Support::Reloaded.const_defined?(:Card, false)

    Dir.mktmpdir do |folder|
      file = File.join(folder, "card.rb")

      File.write(file, "class Support::Reloaded::Card < DSPyRb::Types::Record\n  #{fields}\nend\n")
      load(file)
    end
  end

  def reading(type = Support::Reloaded::Card)
    signature = Class.new(DSPyRb::Signature) do
      input :question, String
      output :card, type
    end

    DSPyRb::Predict[signature]
  end
end

RSpec.describe "A program built before its record gained a field", :one_python, :quiet do
  include_context "with a record defined from its file"

  let(:row) { DSPyRb::Example[question: "Ana", card: { name: "Ana" }].with_inputs(:question) }

  let(:evaluate) { DSPyRb::Evaluate[devset: [row], metric: ->(*) { 1.0 }] }

  let(:bootstrap) { DSPyRb::BootstrapFewShot[metric: ->(*) { true }] }

  let(:listened) { [DSPyRb::StreamListener["card"]] }

  {
    "a call" => ->(read) { read.call(question: "Ana") },
    "a Module's call" => ->(read) { Support::Programs::Holding.new(reading, read, read).call(question: "Ana") },
    "an evaluate" => ->(read) { evaluate.call(read) },
    "a compile's teacher" => ->(read) { bootstrap.compile(reading, trainset: [row], teacher: read) },
    "a stream" => ->(read) { DSPyRb.streamify(read, stream_listeners: listened).call(question: "Ana") { nil } }
  }.each do |run, ran|
    it "refuses #{run}, naming the record, before any model call" do
      read = reading

      define("field :name, String\n  field :phone, String")

      expect { instance_exec(read, &ran) }.to raise_error(DSPyRb::Error, refusal)
      expect(recorded).to eq([])
    end
  end
end

RSpec.describe "A ReAct built before its tool's record lost a field", :one_python do
  include_context "with a record defined from its file"

  it "refuses its call, naming the record, before any model call" do
    tool = Class.new(DSPyRb::Tool) do
      tool_name "keep"
      arg :card, Support::Reloaded::Card

      define_method(:call) { |card:| card.name }
    end

    agent = DSPyRb::ReAct["question -> reply", tools: [tool.new]]
    keep = { name: "keep", args: { card: { name: "Ana" } } }
    submit = { name: "submit", args: { reply: "Kept." } }

    script(
      { match: "keep", fields: { next_thought: "Done.", tool_calls: { tool_calls: [submit] } } },
      { match: "", fields: { next_thought: "Keep it.", tool_calls: { tool_calls: [keep] } } },
      { match: "", fields: { reasoning: "Kept.", reply: "Kept." } }
    )
    define("field :phone, String, default: nil")

    expect { agent.call(question: "Ana") }.to raise_error(DSPyRb::Error, refusal)
    expect(recorded).to eq([])
  end
end

RSpec.describe "A program built before a record it holds in a type changed a field's type", :one_python do
  include_context "with a record defined from its file"

  it "refuses the record in another record, an Optional, a List and a Dict, before any model call" do
    holder = stub_const("Support::Reloaded::Holder", Class.new(DSPyRb::Types::Record))

    holder.field(:card, Support::Reloaded::Card)
    read = reading(DSPyRb::Types::Dict[String, DSPyRb::Types::List[DSPyRb::Types::Optional[holder]]])

    define("field :name, Integer")

    expect { read.call(question: "Ana") }.to raise_error(DSPyRb::Error, refusal)
    expect(recorded).to eq([])
  end
end

RSpec.describe "A program whose record changed in place, or was only reloaded", :one_python do
  include_context "with a record defined from its file"

  it "refuses its call once the record gains a field in place, its class the same" do
    read = reading

    read.call(question: "Ana")
    Support::Reloaded::Card.field(:phone, String, default: "none")

    expect { read.call(question: "Ana") }.to raise_error(DSPyRb::Error, refusal)
  end

  it "runs once the record is only reloaded, giving it as the reloaded class" do
    read = reading

    define("field :name, String")

    expect(read.call(question: "Ana").card).to have_attributes(class: Support::Reloaded::Card, name: "Ana")
  end
end
