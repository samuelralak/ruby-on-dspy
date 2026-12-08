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
    words = %w[Authorization X-Goog-Api-Key access_key credentials session_token]
    vendors = %w[oci_key Ocp-Apim-Subscription-Key Helicone-Auth]
    shown = %w[tokens max_tokens eos_token bos_token input_cost_per_token anthropic-beta]

    expect([*words, *vendors, *shown].grep(described_class::NAME)).to eq([*words, *vendors])
    expect(DSPyRb::Wire::Manifest::CONSTANTS.values_at("cut_at", "key_name"))
      .to eq([described_class::CUT_AT.source, described_class::NAME.source])
  end

  it "hides a URL's password in a value, by the rule Python's save reads too" do
    lm = DSPyRb::LM["openai/m", api_base: "https://user:placeholder-secret@gateway.invalid/v1"]

    expect(lm.inspect).to include("https://user:[hidden]@gateway.invalid/v1")
    expect(DSPyRb::Wire::Manifest::CONSTANTS["userinfo"]).to eq(described_class::USERINFO.source.sub("\\K", ""))
  end

  it "shows a struct's every key, an absent one as nil" do
    failure = DSPyRb::Wire::Failure.new(ancestry: ["KeyError"], message: "m", retryable: false)

    expect(failure.inspect).to eq('#<DSPyRb::Wire::Failure ancestry=["KeyError"] message="m" retryable=false>')
    expect(DSPyRb::Wire::Refused.new(reason: "r").inspect).to include("id=nil")
  end
end

RSpec.describe DSPyRb::Secrets, "in a query" do
  it "hides its parameters by a query's own names, a bare key and LiteLLM's among them, and no key elsewhere" do
    query = { "api-version" => "2024-10-21", "key" => "placeholder", "sig" => "placeholder" }
    shown = { "api-version" => "2024-10-21", "key" => "[hidden]", "sig" => "[hidden]" }

    expect(described_class.hidden(extra_query: query, prompt_cache: { key: "affinity" }))
      .to eq(extra_query: shown, prompt_cache: { key: "affinity" })
    expect(%w[accessToken authToken passwd]).to all(match(described_class::QUERY))
    expect(DSPyRb::Wire::Manifest::CONSTANTS.values_at("query_name", "queried"))
      .to eq([described_class::QUERY.source, described_class::QUERIED])
  end
end

RSpec.describe DSPyRb::Secrets, "in an error's message" do
  # Each message as an error may quote a made-up key, and the message shown.
  {
    "403 X-Auth-Token: Zq7tR2vX" => "403 X-Auth-Token: [hidden]",
    "GET /v1?q=1&access_token=Zq7tR2vX" => "GET /v1?q=1&access_token=[hidden]",
    "401 Authorization: Basic dXNlcjpwYXNz" => "401 Authorization: Basic [hidden]",
    %(body {"password": "correct horse battery"}) => %(body {"password": "[hidden]"}),
    %(body "{\\"api_key\\":\\"Zq7tR2vX\\"}") => %(body "{\\"api_key\\":\\"[hidden]\\"}"),
    "secret_key: Zq7tR2vX" => "secret_key: [hidden]"
  }.each do |message, shown|
    it "hides the value after a key's name in #{message.inspect}" do
      expect(described_class.redacted(message)).to eq(shown)
    end
  end

  it "hides a URL's password, keeping its user, host and port" do
    message = "no connection to postgres://app:Zq7tR2vX@db.test:5432/app or https://x.test:8080/v1"

    expect(described_class.redacted(message)).to eq(message.sub("Zq7tR2vX", "[hidden]"))
  end

  it "keeps counts after a plural, ids and ordinary words" do
    message = "max_tokens: 4096, prompt_tokens: 12 for 550e8400-e29b-41d4-a716-446655440000; the token expired"

    expect(described_class.redacted(message)).to eq(message)
  end
end

RSpec.describe DSPyRb::Secrets, "in an error's message, by a key's prefix" do
  it "hides more providers' keys by their prefix, and a JWT by its shape, keeping names that only start alike" do
    made = "Zq7tR2vXqP" * 3
    keys = %w[ghp_ gho_ ghs_ github_pat_ hf_ gsk_ xai- pplx- r8_ glpat- xoxb- xoxp- rk_live_].map { "#{_1}#{made}" }
    jwts = ["eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.#{made}", "eyJhbGciOiJub25lIn0.eyJzdWIiOiIxIn0."]
    shown = [*keys, *jwts].to_h { ["401 for #{_1}", "401 for [hidden]"] }
    kept = "HF_HUB_DOWNLOAD_TIMEOUT, hf_hub_download, xai-grok-2 and r8_2023 failed"

    expect([*shown.keys, kept].map { described_class.redacted(_1) }).to eq([*shown.values, kept])
  end

  it "reads text a JWT's start repeats through in linear time" do
    text = "eyJ-" * 25_000

    expect(Support.quietly { described_class.redacted(text) }.value(2)).to eq(text)
  end
end
