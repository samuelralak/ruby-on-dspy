# frozen_string_literal: true

require_relative "../support/docs/rails"

RSpec.describe Docs::Rails do
  it "gives no key from its credentials, as an app with none stored" do
    expect(described_class.application.credentials.openai_api_key).to be_nil
  end
end
