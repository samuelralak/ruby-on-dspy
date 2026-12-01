# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Registry, "refusing" do
  it "refuses a Python whose versions are not this gem's, naming setup" do
    stub_const("DSPyRb::DSPY_VERSION", "3.4.0")

    fresh_python do
      expect { described_class.current }
        .to raise_error(DSPyRb::SetupError, /DSPy 3\.5\.0 on .*, but .*DSPy 3\.4\.0 .*run `ruby-on-dspy setup`/)
    end
  end

  it "refuses a Python of another minor, naming setup" do
    stub_const("DSPyRb::PYTHON_VERSION", "3.11")

    fresh_python do
      expect { described_class.current }
        .to raise_error(DSPyRb::SetupError, /on Python 3\.12, but .* on Python 3\.11: run `ruby-on-dspy setup`/)
    end
  end

  it "refuses to spawn without an environment, naming setup" do
    Dir.mktmpdir do |empty|
      fresh_python(environment: empty) do
        expect { described_class.current }.to raise_error(DSPyRb::SetupError, /run `ruby-on-dspy setup`/)
      end
    end
  end
end
