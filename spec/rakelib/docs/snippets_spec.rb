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
end
