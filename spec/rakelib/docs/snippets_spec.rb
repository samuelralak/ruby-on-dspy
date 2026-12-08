# frozen_string_literal: true

require_relative "../../../rakelib/docs/snippets"

RSpec.describe Docs::Snippets do
  it "keeps each snippet as its example writes it now" do
    expect(described_class.stale).to be_empty
  end

  it "keeps no snippet whose example is gone" do
    expect(described_class.orphaned).to be_empty
  end

  it "has every snippet a page imports" do
    expect(described_class.missing).to be_empty
  end

  it "has a page that shows every snippet, rendering the name it imports it as, so no example goes unseen" do
    expect(described_class.unshown).to be_empty
  end

  it "shows word for word, in another example, each part an example leaves out as unchanged" do
    expect(described_class.unmatched).to be_empty
  end

  it "names the first line of a part left out as unchanged that differs from the code another example shows" do
    code = { "a.rb" => "ASKS = 0.5\n", "b.rb" => "# part: unchanged\nASKS = 0.6\n\n# part: rule\nputs ASKS\n" }

    allow(described_class).to receive(:run).and_return(code.keys)
    allow(described_class).to receive(:source) { code.fetch(_1) }

    expect(described_class.unmatched).to eq(["b.rb: ASKS = 0.6"])
  end
end
