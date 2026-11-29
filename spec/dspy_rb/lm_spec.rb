# frozen_string_literal: true

RSpec.describe DSPyRb::LM, "as it is made" do
  it "is the wire's own LM, built in one step with DSPy's open option set whole" do
    lm = described_class["openai/gpt-4.1-mini", temperature: 1.0, model_type: "chat", api_key_env: "TASK_KEY"]

    expect(described_class).to equal(DSPyRb::Wire::LM)
    expect(lm.to_h).to eq(
      model: "openai/gpt-4.1-mini",
      options: { temperature: 1.0, model_type: "chat" },
      api_key_env: "TASK_KEY"
    )
  end

  it "refuses an unknown or a missing key rather than dropping it" do
    expect(described_class.valid?(model: "openai/m", options: {}, temprature: 1.0)).to be(false)
    expect(described_class.valid?(options: {})).to be(false)
  end

  it "refuses a model or a host of no name as it is made, naming the call, and one of none as needed" do
    expect { described_class[42] }.to raise_error(DSPyRb::Error, "DSPyRb::LM cannot take model as given")
    expect { described_class.host("") }.to raise_error(DSPyRb::Error, "DSPyRb::LM.host cannot take host as given")
    expect { described_class[nil] }.to raise_error(DSPyRb::Error, "DSPyRb::LM needs model")
  end

  it "names a host's own LM" do
    expect(described_class.host(:task)).to eq(DSPyRb::Wire::HostLM.new(host: "task"))
  end
end

RSpec.describe DSPyRb::LM, "given a key" do
  def refused
    raise_error(DSPyRb::Error, /\Aapi_key: is refused: set the key in DSPyRb.config.env/)
  end

  it "refuses it on every path a request is made by, without repeating it" do
    expect { described_class["openai/gpt-4.1-mini", api_key: "sk-test"] }.to refused
    expect { described_class.new(model: "openai/m", options: { "api_key" => "sk-test" }) }.to refused

    expect { DSPyRb::Wire::CallRequest.new(**Support::ChannelPeer::CALL, id: 1, lm: { model: "m", options: { api_key: "k" } }) }
      .to refused
  end

  it "carries the refusal into wire.json, for Python's reader" do
    require_relative "../../rakelib/wire/manifest"

    expect(DSPyRb::Wire::Manifest.to_h.dig("shapes", "LM", "options", "value"))
      .to eq("type" => "values", "constraints" => { "excludes" => "api_key" })
  end
end
