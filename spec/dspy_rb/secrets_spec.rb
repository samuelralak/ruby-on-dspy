# frozen_string_literal: true

require "pp"
require_relative "../../rakelib/wire/manifest"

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
    request = DSPyRb::Wire::CallRequest.new(**Support::ChannelPeer::CALL, id: 1, lm: lm.description)

    expect([lm.inspect, request.inspect]).to all(exclude("a-secret-value", "a-bearer-value", "sk-live"))
    expect(lm.inspect).to include("max_tokens", "400", "X-Trace")
  end

  it "keeps the values themselves, which are the request" do
    expect(lm.description.options[:extra_headers]["Authorization"]).to eq("Bearer a-bearer-value")
  end
end

RSpec.describe DSPyRb::Secrets, "and what looks like a key" do
  it "hides a key wherever it sits in a value, by the one rule Python's scrub reads too" do
    lm = DSPyRb::LM["gemini/m", api_base: "https://example.com/v1?key=AIzaSyD0123456789abcdefghijklmnopqrstu"]

    expect(lm.inspect).to include("https://example.com/v1?key=[hidden]")
    expect(DSPyRb::Wire::Manifest::CONSTANTS["key_like"]).to eq(described_class::KEY_LIKE.source)
  end

  it "hides a name holding a key's word, wider than the words Python's scrub cuts a message at" do
    names = %w[Authorization X-Goog-Api-Key access_key credentials session_token tokens max_tokens]

    expect(names.map { described_class::NAME.match?(_1) }).to eq(([true] * 5) + ([false] * 2))
    expect(DSPyRb::Wire::Manifest::CONSTANTS["cut_at"]).to eq(described_class::CUT_AT.source)
  end

  it "shows a struct's every key, an absent one as nil, a field named attributes among them" do
    stop = DSPyRb::Wire::Stop.new(python_class: "pilot.Cap", attributes: { code: 75 })

    expect(stop.inspect).to eq('#<DSPyRb::Wire::Stop python_class="pilot.Cap" attributes={code: 75}>')
    expect(DSPyRb::Wire::Refused.new(reason: "r").inspect).to include("id=nil")
  end
end
