# frozen_string_literal: true

require_relative "../support/conformance/conformance"

RSpec.describe Conformance::Fixtures, "fetching a case's files" do
  let(:folder) { Dir.mktmpdir("ruby-on-dspy-fixtures-") }

  before { stub_const("Conformance::Fixtures::FOLDER", folder) }

  after { FileUtils.rm_rf(folder) }

  # A URL of the stand-in's whose answer changes with each request it records.
  let(:url) { "#{Support.provider}/__recorded" }

  it "downloads each file once, names it missing until then, and keeps it, though the source changes after" do
    kase = Conformance::Case.new(example: "x#1", translation: Class, outcomes: [], data: [url])

    Support.script

    expect(described_class.missing(kase)).to eq(["__recorded"])

    described_class.fetch([url])
    fetched = File.read(File.join(described_class.files, "__recorded"))

    Net::HTTP.post(URI("#{Support.provider}/v1/responses"), JSON.generate(model: "m", input: "Hi"))
    described_class.fetch([url])

    expect([described_class.missing(kase), File.read(File.join(described_class.files, "__recorded"))])
      .to eq([[], fetched])
    expect(Support.recorded.size).to eq(1)
  end

  it "leaves no file for a download that fails, so it is fetched again" do
    expect { described_class.fetch(["http://127.0.0.1:1/missing.jsonl"]) }.to raise_error(SystemCallError)
    expect(Dir.children(described_class.files)).to eq([])
  end
end
