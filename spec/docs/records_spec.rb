# frozen_string_literal: true

require_relative "../support/docs/records"

RSpec.describe Docs::Records::Account do
  it "gives its articles that mention a word, whatever its case, up to the limit, with the columns asked" do
    found = described_class.find_by!(name: "Acme").articles.mentioning("REFUND").limit(1).as_json(only: %i[id title])

    expect(found).to eq([{ "id" => 1, "title" => "Refunds for double charges" }])
  end
end

RSpec.describe Docs::Records do
  before { described_class.reset }

  it "notes each search, by the account it was made for and its word" do
    Docs::Records::Account.find_by!(name: "Acme").articles.mentioning("refund").limit(3)

    expect(described_class.searches).to eq([%w[Acme refund]])
  end
end
