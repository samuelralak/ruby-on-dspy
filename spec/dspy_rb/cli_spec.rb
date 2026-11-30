# frozen_string_literal: true

require "open3"
require "rbconfig"
require "dspy_rb/cli"

RSpec.describe DSPyRb::CLI, "doctor" do
  let(:out) { StringIO.new }

  let(:err) { StringIO.new }

  it "passes on a built environment, after a round trip with Python", :python do
    expect(described_class.run(["doctor"], out:, err:)).to eq(0)
    expect(out.string.lines.map { _1[/\A\S+ [^:]+/] }).to eq(
      ["ok   uv", "ok   python folder", "ok   environment", "ok   data group", "ok   hello", "ok   describe"]
    )
    expect(out.string).to include("data group: installed")
    expect(out.string).to include("hello: dspy-rb #{DSPyRb::VERSION}, DSPy #{DSPyRb::DSPY_VERSION}, Python 3.12")
  end

  it "fails on a missing environment, naming setup" do
    Dir.mktmpdir do |empty|
      fresh_python(environment: empty) do
        expect(described_class.run(["doctor"], out:, err:)).to eq(1)
      end
    end

    expect(out.string).to include("FAIL environment:", "FAIL Python: no dspy-rb environment")
    expect(out.string).to include("ok   data group: not installed: `dspy-rb setup --with data` adds")
  end
end

RSpec.describe DSPyRb::CLI, "setup and usage" do
  include Support::Setups

  let(:out) { StringIO.new }

  let(:err) { StringIO.new }

  it "answers anything but setup or doctor with its usage, as sysexits' EX_USAGE" do
    runs = [["bogus"], [], %w[setup --with], %w[setup --with dev]].map { described_class.run(_1, out:, err:) }

    expect(runs).to eq([64] * 4)
    expect(err.string).to eq("usage: dspy-rb setup [--with data] | dspy-rb doctor\n" * 4)
  end

  it "runs setup, with the data group when asked, and reports it done" do
    uv = Support::StandInUv.place(managed_uv)

    isolated do
      expect(described_class.run(["setup"], out:, err:)).to eq(0)
      expect(described_class.run(%w[setup --with data], out:, err:)).to eq(0)
    end

    synced = Support::StandInUv.calls(uv).select { _1.start_with?("sync") }

    expect(out.string).to include("dspy-rb setup: the environment is at")
    expect(synced.map { _1.include?("--group data") }).to eq([false, true])
  end
end

RSpec.describe DSPyRb::CLI, "setup, with an environment its cleanup cannot remove" do
  include Support::Setups

  it "names it after the success line and still exits 0" do
    out = StringIO.new
    stuck = File.dirname(planted("0.0.1/0123456789ab/venv", File.join(root, "dspy-rb-0123", "python")))

    Support::StandInUv.place(managed_uv)
    allow(FileUtils).to receive(:rm_r).and_call_original
    allow(FileUtils).to receive(:rm_r).with(stuck).and_raise(Errno::EACCES, stuck)

    expect(isolated { described_class.run(["setup"], out:, err: StringIO.new) }).to eq(0)
    expect(out.string.lines.last(2)).to match(
      [
        a_string_starting_with("dspy-rb setup: the environment is at"),
        "dspy-rb setup: kept #{stuck}: Permission denied - #{stuck}\n"
      ]
    )
  end
end

RSpec.describe DSPyRb::CLI, "as the commands load" do
  include Support::Setups

  let(:out) { StringIO.new }

  it "fails doctor's uv line when no uv will do, naming what setup does" do
    isolated { described_class.run(["doctor"], out:, err: StringIO.new) }

    expect(out.string).to include("FAIL uv: none: `dspy-rb setup` fetches uv #{DSPyRb::Setup::Uv::RELEASE}")
  end

  it "is loaded by exe/dspy-rb alone, never by an app's require" do
    probe = 'require "dspy_rb"; print defined?(DSPyRb::CLI).inspect'
    loaded, = Open3.capture2(RbConfig.ruby, "-I", File.join(Support::ROOT, "lib"), "-e", probe)

    expect(loaded).to eq("nil")
  end
end
