# frozen_string_literal: true

RSpec.describe DSPyRb::Setup::CLI, "doctor" do
  let(:out) { StringIO.new }

  let(:err) { StringIO.new }

  it "passes on a built environment, after a round trip with Python", :python do
    expect(described_class.run(["doctor"], out:, err:)).to eq(0)
    expect(out.string.lines.map { _1[/\A\S+ [^:]+/] }).to eq(
      ["ok   uv", "ok   python folder", "ok   environment", "ok   hello", "ok   describe"]
    )
    expect(out.string).to include("hello: dspy-rb #{DSPyRb::VERSION}, DSPy #{DSPyRb::DSPY_VERSION}, Python 3.12")
  end

  it "fails on a missing environment, naming setup" do
    Dir.mktmpdir do |empty|
      fresh_python(environment: empty) do
        expect(described_class.run(["doctor"], out:, err:)).to eq(1)
      end
    end

    expect(out.string).to include("FAIL environment:", "FAIL Python: no dspy-rb environment")
  end
end

RSpec.describe DSPyRb::Setup::CLI, "setup and usage" do
  include Support::Setups

  let(:out) { StringIO.new }

  let(:err) { StringIO.new }

  it "answers anything but setup or doctor with its usage, as sysexits' EX_USAGE" do
    expect([described_class.run(["bogus"], out:, err:), described_class.run([], out:, err:)]).to eq([64, 64])
    expect(err.string).to eq("usage: dspy-rb setup | dspy-rb doctor\n" * 2)
  end

  it "runs setup and reports it done" do
    Support::StandInUv.place(managed_uv)

    isolated { expect(described_class.run(["setup"], out:, err:)).to eq(0) }

    expect(out.string).to include("dspy-rb setup: the environment is at")
  end
end
