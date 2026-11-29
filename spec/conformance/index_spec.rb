# frozen_string_literal: true

require_relative "../support/conformance/conformance"
require_relative "../support/conformance/index"

RSpec.describe Conformance::Index do
  let(:index) { described_class.read }

  it "is what the inventory's examples.json and the cases give now, so a clone regenerates it alike" do
    expect(described_class.entries).to eq(index)
  end

  it "lists all 633 of the site's Python examples, each with one of the four statuses" do
    expect(index.size).to eq(633)
    expect(index.values.map { _1["status"] }.uniq.sort).to eq(%w[case pending python_only ruby_port])
  end

  it "marks each case's example a case, and every case it marks is one" do
    cases = index.select { |_, entry| entry["status"] == "case" }.keys

    expect(cases).to match_array(Conformance::CASES.map(&:example))
    expect(cases.size).to eq(39)
  end

  it "gives each pending example what it waits for, and each of Python's alone its reasons" do
    pending = index.values.select { _1["status"] == "pending" }
    python_only = index.values.select { _1["status"] == "python_only" }

    expect(pending).to all(include("waits_for" => a_collection_including(an_instance_of(String))))
    expect(python_only).to all(include("because" => a_collection_including(an_instance_of(String))))
    expect(python_only.size).to eq(159)
  end
end
