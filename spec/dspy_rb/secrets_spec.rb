# frozen_string_literal: true

require "pp"

RSpec.describe DSPyRb::Secrets, "in the settings" do
  around do |example|
    saved = DSPyRb.config.env

    DSPyRb.config.env = { "OPENAI_API_KEY" => "sk-placeholder-0123456789" }
    example.run
  ensure
    DSPyRb.config.env = saved
  end

  it "shows env's names, never its values, however the settings are printed" do
    env = DSPyRb.config.env
    printed = [DSPyRb.config.inspect, DSPyRb.config.to_h.inspect, PP.pp(DSPyRb.config, +""), env.inspect, env.to_s]

    expect(printed).to all(exclude("sk-placeholder"))
    expect(env.inspect).to include("OPENAI_API_KEY")
  end

  it "still hands Python the values it starts with" do
    expect(DSPyRb.config.env.variables).to eq("OPENAI_API_KEY" => "sk-placeholder-0123456789")
  end
end

RSpec.describe DSPyRb::Secrets, "in what travels" do
  let(:lm) do
    DSPyRb::LM[
      "openai/m",
      max_tokens: 400,
      aws_secret_access_key: "a-secret-value",
      extra_headers: { "Authorization" => "Bearer a-bearer-value", "X-Trace" => "sk-live-0123456789" }
    ]
  end

  it "hides key-like options in an LM and in a request that holds it, at any depth" do
    request = DSPyRb::Wire::CallRequest.new(**Support::ChannelPeer::CALL, id: 1, lm:)

    expect([lm.inspect, request.inspect]).to all(exclude("a-secret-value", "a-bearer-value", "sk-live"))
    expect(lm.inspect).to include("max_tokens", "400", "X-Trace")
  end

  it "keeps the values themselves, which are the request" do
    expect(lm.options[:extra_headers]["Authorization"]).to eq("Bearer a-bearer-value")
  end
end
