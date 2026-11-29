# frozen_string_literal: true

RSpec.describe DSPyRb::LM, "as it is made" do
  it "is a program holding the wire's LM, built in one step with DSPy's open option set whole" do
    lm = described_class["openai/gpt-4.1-mini", temperature: 1.0, model_type: "chat", api_key_env: "TASK_KEY"]

    expect(described_class).not_to be < Dry::Struct
    expect(lm.description).to be_a(DSPyRb::Wire::LM)
    expect(lm.description.to_h).to eq(
      model: "openai/gpt-4.1-mini",
      options: { temperature: 1.0, model_type: "chat" },
      api_key_env: "TASK_KEY"
    )
  end

  it "describes itself by a strict value, which refuses an unknown or a missing key rather than dropping it" do
    expect(DSPyRb::Wire::LM.valid?(model: "openai/m", options: {}, temprature: 1.0)).to be(false)
    expect(DSPyRb::Wire::LM.valid?(options: {})).to be(false)
  end

  it "refuses a model or a host of no name as it is made, naming the call, and one of none as needed" do
    expect { described_class[42] }.to raise_error(DSPyRb::Error, "DSPyRb::LM cannot take model as given")
    expect { described_class.host("") }.to raise_error(DSPyRb::Error, "DSPyRb::LM.host cannot take host as given")
    expect { described_class[nil] }.to raise_error(DSPyRb::Error, "DSPyRb::LM needs model")
  end

  it "names a host's own LM" do
    expect(described_class.host(:task).description).to eq(DSPyRb::Wire::HostLM.new(host: "task"))
  end
end

RSpec.describe DSPyRb::LM, "made by new" do
  it "is refused from anything but its description, advising its builders" do
    expect { described_class.new("openai/gpt-4.1-mini") }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::LM.new takes the description Python builds it from: make one with DSPyRb::LM[model] or " \
      "DSPyRb::LM.host(name)"
    )
  end
end

RSpec.describe DSPyRb::LM, "given a key" do
  def refused
    raise_error(DSPyRb::Error, /\Aapi_key: is refused: set the key in DSPyRb.config.env/)
  end

  it "refuses it on every path a request is made by, without repeating it" do
    expect { described_class["openai/gpt-4.1-mini", api_key: "sk-test"] }.to refused
    expect { DSPyRb::Wire::LM.new(model: "openai/m", options: { "api_key" => "sk-test" }) }.to refused

    expect { DSPyRb::Wire::CallRequest.new(**Support::ChannelPeer::CALL, id: 1, lm: { model: "m", options: { api_key: "k" } }) }
      .to refused
  end

  it "carries the refusal into wire.json, for Python's reader" do
    require_relative "../../rakelib/wire/manifest"

    expect(DSPyRb::Wire::Manifest.to_h.dig("shapes", "LM", "options", "value"))
      .to eq("type" => "values", "constraints" => { "excludes" => "api_key" })
  end
end
