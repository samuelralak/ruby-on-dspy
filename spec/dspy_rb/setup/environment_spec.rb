# frozen_string_literal: true

RSpec.describe DSPyRb::Setup::Environment do
  let(:root) { Dir.mktmpdir }

  let(:out) { StringIO.new }

  after { FileUtils.rm_rf(root) }

  # The environment's root moved, and the real uv off the PATH, for the block only.
  def isolated(&)
    saved = [DSPyRb.config.environment, ENV.fetch("PATH")]

    DSPyRb.config.environment = root
    ENV["PATH"] = "/usr/bin:/bin"
    yield
  ensure
    DSPyRb.config.environment, ENV["PATH"] = saved
  end

  it "lays the environment out under its root: a shared CPython, a venv per gem version, a managed uv" do
    isolated do
      expect(described_class.python_folder).to eq(File.join(root, "python"))
      expect(described_class.venv).to eq(File.join(root, DSPyRb::VERSION, "venv"))
      expect(described_class.uv_path).to eq(File.join(root, "uv", DSPyRb::Setup::Uv::RELEASE, "uv"))
    end
  end

  it "never builds the environment at runtime, naming setup instead" do
    isolated do
      expect { described_class.python }.to raise_error(DSPyRb::SetupError, /no dspy-rb environment .* `dspy-rb setup`/)
    end
  end

  it "installs a managed CPython 3.12 with no links, syncs the lock, and names the gem's Python package" do
    uv = Support::StandInUv.place(File.join(root, "uv", DSPyRb::Setup::Uv::RELEASE, "uv"))

    isolated { described_class.setup(out:) }

    venv = File.join(root, DSPyRb::VERSION, "venv")
    settings = "#{venv} | #{File.join(root, "python")} | only-managed"

    expect(Support::StandInUv.calls(uv)).to eq(
      [
        "python install --no-bin #{DSPyRb::PYTHON_VERSION} | #{settings}",
        "sync --locked --no-dev --project #{described_class::PROJECT} | #{settings}"
      ]
    )
    expect(
      File.read(
        File.join(
          venv,
          "lib",
          "python3.12",
          "site-packages",
          "dspy_rb.pth"
        )
      )
    ).to eq("#{described_class::PROJECT}\n")
    expect(out.string).to include("the environment is at #{venv}")
  end

  it "fetches the pinned uv when none will do, then sets up with it" do
    releases = File.join(root, "releases")

    Support::StandInUv.release(releases)

    Support::StandInUv.serving(releases) { |base| isolated { described_class.setup(out:, releases: base) } }

    expect(out.string).to include("no uv #{DSPyRb::Setup::Uv::RELEASE} or later on the PATH; fetching it")
    expect(Support::StandInUv.calls(File.join(root, "uv", DSPyRb::Setup::Uv::RELEASE, "uv")).size).to eq(2)
  end

  it "names the uv command that failed" do
    Support::StandInUv.place(File.join(root, "uv", DSPyRb::Setup::Uv::RELEASE, "uv"))
    ENV["STAND_IN_UV_FAILS"] = "1"

    expect { isolated { described_class.setup(out:) } }
      .to raise_error(
        DSPyRb::SetupError,
        "`uv python install --no-bin #{DSPyRb::PYTHON_VERSION}` failed; its output above says why"
      )
  ensure
    ENV.delete("STAND_IN_UV_FAILS")
  end
end
