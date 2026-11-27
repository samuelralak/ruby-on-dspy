# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Registry do
  let(:predictor) { DSPyRb::Predict["question -> answer"] }

  describe "attached to a host that runs Python" do
    it "takes the host's threads and deadline from its welcome" do
      host = Support::Host.new { |request| request[:kind] == "hello" ? Support.welcome(request[:id]) : nil }

      fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task)) do
        expect(described_class.current.welcome.host.threads).to eq(2)
        expect { predictor.call(question: "?") }.to raise_error(DSPyRb::Unavailable, "no reply within 0.5 s")
      end
    end

    it "is never replaced once lost: the host owns it" do
      host = Support::Host.new { |request| request[:kind] == "hello" ? Support.welcome(request[:id]) : nil }

      fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task)) do
        lost = described_class.current

        host.stop
        expect { predictor.call(question: "?") }.to raise_error(DSPyRb::Unavailable)
        expect(described_class.current).to equal(lost)
        expect { predictor.call(question: "?") }.to raise_error(DSPyRb::Unavailable, /closed|ended/)
      end
    end

    it "refuses a host whose versions are not this gem's, naming setup" do
      host = Support::Host.new { |request| Support.welcome(request[:id], dspy: "3.4.0") }

      fresh_python(attach: host.attach) do
        expect { described_class.current }.to raise_error(DSPyRb::SetupError, /DSPy 3.4.0 .* run `dspy-rb setup`/)
      end
    end
  end

  it "refuses to spawn without an environment, naming setup" do
    Dir.mktmpdir do |empty|
      fresh_python(environment: empty) do
        expect { described_class.current }.to raise_error(DSPyRb::SetupError, /run `dspy-rb setup`/)
      end
    end
  end
end
