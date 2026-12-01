# frozen_string_literal: true

require_relative "../support/gem/layers"

RSpec.describe Layers do
  it "keeps the shared files to themselves, and each layer to itself and those below it" do
    expect(described_class.stray(%w[errors secrets version], %i[])).to eq([])
    expect(described_class.stray(%w[wire], %i[wire])).to eq([])
    expect(described_class.stray(%w[values], %i[values wire])).to eq([])
    expect(described_class.stray(%w[setup], %i[setup values wire])).to eq([])
    expect(described_class.stray(%w[runtime], %i[runtime setup values wire])).to eq([])
    expect(described_class.stray(%w[execution], %i[execution runtime setup values wire])).to eq([])
  end

  it "knows every layer the gem's files are in, so a new one cannot go unchecked" do
    found = Dir[File.join(Layers::LIB, "**", "*.rb")].map { described_class.layer(_1) }.uniq

    expect(found).to match_array(%i[api shared wire values setup runtime execution])
  end

  it "reads each file in the API's folders as the API" do
    files = Dir[File.join(Layers::LIB, "{#{Layers::API.join(",")}}", "**", "*.rb")]

    expect(files.map { described_class.layer(_1) }.uniq).to eq(%i[api])
  end

  it "defines each API folder's names flat in DSPyRb, never in a namespace named for the folder" do
    expect(described_class.nested).to eq([])
  end

  it "keeps the top to the shared files, the layers' entries, the command and API files no folder holds" do
    expect(described_class.loose).to eq([])
  end
end
