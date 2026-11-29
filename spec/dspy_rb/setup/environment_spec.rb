# frozen_string_literal: true

RSpec.describe DSPyRb::Setup::Environment, "its folders" do
  include Support::Setups

  it "lays the environment out under its root: a shared CPython, a venv per gem version, a managed uv" do
    isolated do
      expect(described_class.python_folder).to eq(File.join(root, "python"))
      expect(described_class.venv).to eq(File.join(root, DSPyRb::VERSION, "venv"))
      expect(described_class.uv_path).to eq(managed_uv)
    end
  end

  it "never builds the environment at runtime, naming setup instead" do
    isolated do
      expect { described_class.python }.to raise_error(DSPyRb::SetupError, /no dspy-rb environment .* `dspy-rb setup`/)
    end
  end
end

RSpec.describe DSPyRb::Setup::Environment, ".setup" do
  include Support::Setups

  let(:out) { StringIO.new }

  it "installs a managed CPython 3.12 with no links, syncs the lock, and names the gem's Python package" do
    uv = Support::StandInUv.place(managed_uv)

    isolated { described_class.setup(out:) }

    venv = File.join(root, DSPyRb::VERSION, "venv")
    settings = "#{venv} | #{File.join(root, "python")} | only-managed"
    pth = File.join(venv, "lib", "python3.12", "site-packages", "dspy_rb.pth")

    expect(Support::StandInUv.calls(uv)).to eq(
      [
        "python install --no-bin #{DSPyRb::PYTHON_VERSION} | #{settings}",
        "sync --locked --no-default-groups --compile-bytecode --project #{described_class::PROJECT} | #{settings}"
      ]
    )
    expect([File.read(pth), out.string]).to match(["#{described_class::PROJECT}\n", /the environment is at #{venv}/])
  end

  it "installs an optional group only when it is asked for, and refuses one the lock does not hold" do
    uv = Support::StandInUv.place(managed_uv)

    isolated { described_class.setup(out:, groups: ["data"]) }

    expect(Support::StandInUv.calls(uv).last).to start_with("sync --locked --no-default-groups --group data --compile")
    expect { described_class.setup(out:, groups: ["dev"]) }.to raise_error(DSPyRb::SetupError, /no group dev: data/)
  end
end

RSpec.describe DSPyRb::Setup::Environment, "its optional groups" do
  it "names each by the packages python/pyproject.toml's own group of that name adds" do
    groups = Support.python_json(<<~PYTHON)
      import json, re, tomllib
      groups = tomllib.load(open("#{described_class::PROJECT}/pyproject.toml", "rb"))["dependency-groups"]
      print(json.dumps({g: [re.split(r"[ =@<>]", r)[0].replace("-", "_") for r in groups[g]] for g in groups if g != "dev"}))
    PYTHON

    expect(described_class::GROUPS).to eq(groups)
  end
end

RSpec.describe DSPyRb::Setup::Environment, ".installed?" do
  include Support::Setups

  # The venv's record of each package given, as an install leaves it.
  def holding(*packages)
    site = File.join(root, DSPyRb::VERSION, "venv", "lib", "python3.12", "site-packages")

    packages.each { FileUtils.mkdir_p(File.join(site, "#{_1}-1.0.dist-info")) }
  end

  it "takes a group for installed only once the environment holds every package it adds" do
    holding("datasets")

    expect(isolated { described_class.installed?("data") }).to be(false)

    holding("math_equivalence")

    expect(isolated { described_class.installed?("data") }).to be(true)
  end
end

RSpec.describe DSPyRb::Setup::Environment, ".setup with no uv" do
  include Support::Setups

  let(:out) { StringIO.new }

  it "fetches the pinned uv when none will do, then sets up with it" do
    checksums = Support::StandInUv.release(releases)

    Support::StandInUv.serving(releases) { |base| isolated { described_class.setup(out:, releases: base, checksums:) } }

    expect(out.string).to include("no uv #{DSPyRb::Setup::Uv::RELEASE} or later on the PATH; fetching it")
    expect(Support::StandInUv.calls(managed_uv).size).to eq(2)
  end

  it "names the uv command that failed" do
    Support::StandInUv.place(managed_uv)
    ENV["STAND_IN_UV_FAILS"] = "1"

    expect { isolated { described_class.setup(out:) } }
      .to raise_error(DSPyRb::SetupError, "`uv python install --no-bin 3.12` failed; its output above says why")
  ensure
    ENV.delete("STAND_IN_UV_FAILS")
  end
end

RSpec.describe DSPyRb::Setup::Environment, ".python" do
  include Support::Setups

  # A venv whose Python runs, and whose dspy_rb.pth names `served`.
  def built(served)
    venv = File.join(root, DSPyRb::VERSION, "venv")
    site = File.join(venv, "lib", "python3.12", "site-packages")

    FileUtils.mkdir_p([File.join(venv, "bin"), site])
    File.write(File.join(venv, "bin", "python"), "#!/bin/sh\n")
    File.chmod(0o755, File.join(venv, "bin", "python"))
    File.write(File.join(site, "dspy_rb.pth"), "#{served}\n")
  end

  it "refuses an environment that serves dspy-rb from another folder, naming setup" do
    built("/elsewhere/python")

    isolated do
      expect { described_class.python }
        .to raise_error(DSPyRb::SetupError, %r{serves dspy-rb from /elsewhere/python, not .+: run `dspy-rb setup`})
    end
  end

  it "gives the Python of one that serves this gem's own folder" do
    built(described_class::PROJECT)

    isolated { expect(described_class.python).to eq(File.join(root, DSPyRb::VERSION, "venv", "bin", "python")) }
  end
end
