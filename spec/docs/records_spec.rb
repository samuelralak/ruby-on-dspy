# frozen_string_literal: true

require_relative "../support/docs/records"

RSpec.describe Docs::Records::Account do
  it "gives its articles that mention a word, whatever its case, up to the limit, with the columns asked" do
    found = described_class.find_by!(name: "Acme").articles.mentioning("CHARGED").limit(1).as_json(only: %i[id title])

    expect(found).to eq([{ "id" => 1, "title" => "Refunds for double charges" }])
  end

  it "gives no articles for an account that has none" do
    expect(described_class.find_by!(name: "Other").articles.mentioning("charged").as_json(only: %i[id])).to eq([])
  end
end

RSpec.describe Docs::Records do
  before { described_class.reset }

  it "notes each search, by the account it was made for and its word" do
    Docs::Records::Account.find_by!(name: "Acme").articles.mentioning("charged").limit(3)

    expect(described_class.searches).to eq([%w[Acme charged]])
  end
end
