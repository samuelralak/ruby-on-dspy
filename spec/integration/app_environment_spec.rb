# frozen_string_literal: true

# DSPy's Python inherits the app's environment, so a key there needs nothing in config.env (the owner, 2026-11-30).
RSpec.describe "A key only in the app's environment" do
  key = "sk-only-in-the-apps-environment-0000"

  around do |example|
    saved = ENV.fetch("OPENAI_API_KEY", nil)

    ENV["OPENAI_API_KEY"] = example.metadata[:key]
    Support.fresh_python(lm: Support.openai, env: Support::HUGGING_FACE, &example)
  ensure
    ENV["OPENAI_API_KEY"] = saved
  end

  before { Support.script({ text: "[[ ## answer ## ]]\nParis\n\n[[ ## completed ## ]]" }) }

  it "reaches DSPy with nothing in config.env", key: do
    expect(DSPyRb.config.env.variables.keys).not_to include("OPENAI_API_KEY")
    expect(DSPyRb::Predict["question -> answer"].call(question: "Capital of France?").answer).to eq("Paris")
    expect(Support.recorded.last["headers"]["authorization"]).to eq("Bearer #{key}")
  end

  it "is missing, as a control, when the environment has none either", key: nil do
    expect { DSPyRb::Predict["question -> answer"].call(question: "Capital of France?") }
      .to raise_error(DSPyRb::LMNotConfiguredError)
  end
end
