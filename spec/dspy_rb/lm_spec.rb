# frozen_string_literal: true

RSpec.describe DSPyRb::LM do
  it "passes DSPy's open option set whole, in the wire's description" do
    lm = described_class["openai/gpt-4.1-mini", temperature: 1.0, model_type: "chat", api_key_env: "TASK_KEY"]

    expect(lm.description).to eq(
      DSPyRb::Wire::LM.new(
        model: "openai/gpt-4.1-mini",
        options: { temperature: 1.0, model_type: "chat" },
        api_key_env: "TASK_KEY"
      )
    )
  end

  it "refuses a key without repeating it, pointing to the environment" do
    expect { described_class["openai/gpt-4.1-mini", api_key: "sk-test"] }
      .to raise_error(DSPyRb::Error, /\Aapi_key: is refused: set the key in DSPyRb.config.env/) do |error|
        expect(error.message).not_to include("sk-test")
      end
  end

  it "refuses an unknown or a missing key rather than dropping it" do
    expect { described_class.new(model: "openai/m", options: {}, temprature: 1.0) }
      .to raise_error(Dry::Struct::Error, /unexpected keys \[:temprature\]/)

    expect { described_class.new(options: {}) }.to raise_error(Dry::Struct::Error, /:model is missing/)
  end

  it "names a host's own LM" do
    expect(described_class.host(:task)).to eq(DSPyRb::Wire::HostLM.new(host: "task"))
  end
end
