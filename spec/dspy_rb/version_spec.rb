# frozen_string_literal: true

RSpec.describe "DSPyRb's versions" do
  let(:pyproject) { File.read(File.join(Support::ROOT, "python", "pyproject.toml")) }

  it "runs the one DSPy version python/pyproject.toml pins" do
    expect(pyproject).to include(%("dspy[litellm]==#{DSPyRb::DSPY_VERSION}"))
  end

  it "builds on the CPython minor python/pyproject.toml requires" do
    expect(pyproject).to include(%(requires-python = "==#{DSPyRb::PYTHON_VERSION}.*"))
  end
end
