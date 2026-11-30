# frozen_string_literal: true

require_relative "../support/docs/active_support"

RSpec.describe Docs::ActiveSupport::CurrentAttributes do
  let(:current) { Class.new(described_class) { attribute :account } }

  it "sets an attribute for the block only, giving what the block gives" do
    current.account = "outer"

    given = current.set(account: "acme") { current.account }

    expect([given, current.account]).to eq(%w[acme outer])
  end

  it "keeps attributes per thread, so a new thread has none" do
    seen = current.set(account: "acme") { Thread.new { current.account }.value }

    expect(seen).to be_nil
  end
end
