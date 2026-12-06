# frozen_string_literal: true

RSpec.describe DSPyRb::Setup::Environment, "its folders" do
  include Support::Setups

  it "lays the environment out under its root: a shared CPython, a venv per gem version and folder, a managed uv" do
    stub_const("#{described_class}::PROJECT", "/apps/one/python")

    isolated do
      expect(described_class.python_folder).to eq(File.join(root, "python"))

      # By shasum, of the folder and its two files' text, none here, so the path is the same in every process.
      expect(described_class.venv).to eq(File.join(root, DSPyRb::VERSION, "af9a6a2bd943", "venv"))
      expect(described_class.uv_path).to eq(managed_uv)
    end
  end

  it "never builds the environment at runtime, naming the venv it looked for and setup" do
    isolated do
      expect { described_class.python }.to raise_error(
        DSPyRb::SetupError,
        "no ruby-on-dspy environment for #{DSPyRb::Setup::Environment::PROJECT} at #{venv}: run " \
        "`ruby-on-dspy setup` with this bundle (RUBY_ON_DSPY_ENVIRONMENT says where)"
      )
    end
  end
end

RSpec.describe DSPyRb::Setup::Environment, "for two gem folders on one version" do
  include Support::Setups

  it "gives each an environment of its own, so setting one up never breaks the other" do
    Support::StandInUv.place(managed_uv)

    # On disk, so neither environment is taken for stale.
    folders = %w[one two].map { FileUtils.mkdir_p(File.join(root, "apps", _1, "python")).first }

    folders.each do |folder|
      stub_const("#{described_class}::PROJECT", folder)

      isolated { described_class.setup(out: StringIO.new) }
    end

    pythons = folders.map do |folder|
      stub_const("#{described_class}::PROJECT", folder)

      isolated { described_class.python }
    end

    expect(pythons.uniq.size).to eq(2)
  end
end

RSpec.describe DSPyRb::Setup::Environment, "for a gem folder whose lock changes in place" do
  include Support::Setups

  it "gives it a new environment when its uv.lock or pyproject.toml changes, and the same one back with both" do
    project = FileUtils.mkdir_p(File.join(root, "app", "python")).first

    stub_const("#{described_class}::PROJECT", project)

    venvs = [%w[a a], %w[b a], %w[b b], %w[a a]].map do |lock, pyproject|
      File.write(File.join(project, "uv.lock"), lock)
      File.write(File.join(project, "pyproject.toml"), pyproject)
      venv
    end

    expect(venvs.map { venvs.index(_1) }).to eq([0, 1, 2, 0])
  end
end

RSpec.describe DSPyRb::Setup::Environment, ".setup" do
  include Support::Setups

  let(:out) { StringIO.new }

  it "installs a managed CPython 3.12 with no links, syncs the lock, and names the gem's Python package" do
    uv = Support::StandInUv.place(managed_uv)

    isolated { described_class.setup(out:) }

    settings = "#{venv} | #{File.join(root, "python")} | only-managed"
    pth = File.join(venv, "lib", "python3.12", "site-packages", "dspy_rb.pth")
    done = "ruby-on-dspy setup: the environment is at #{venv}, serving ruby-on-dspy from #{described_class::PROJECT}\n"

    expect(Support::StandInUv.calls(uv)).to eq(
      [
        "python install --no-bin #{DSPyRb::PYTHON_VERSION} | #{settings}",
        "sync --locked --no-default-groups --compile-bytecode --project #{described_class::PROJECT} | #{settings}"
      ]
    )
    expect([File.read(pth), out.string]).to match(["#{described_class::PROJECT}\n", a_string_ending_with(done)])
  end

  it "installs an optional group only when it is asked for, and refuses one the lock does not hold" do
    uv = Support::StandInUv.place(managed_uv)

    isolated { described_class.setup(out:, groups: ["data"]) }

    expect(Support::StandInUv.calls(uv).last).to start_with("sync --locked --no-default-groups --group data --compile")
    expect { described_class.setup(out:, groups: ["dev"]) }.to raise_error(DSPyRb::SetupError, /no group dev: data/)
  end
end

RSpec.describe DSPyRb::Setup::Environment, ".setup by Ruby's own platform" do
  include Support::Setups

  it "refuses a musl Linux before it runs uv" do
    uv = Support::StandInUv.place(managed_uv)
    refused = "Alpine and other musl Linux aren't supported; use a glibc Linux such as Debian or Ubuntu"

    stub_const("RUBY_PLATFORM", "aarch64-linux-musl")

    expect { isolated { described_class.setup(out: StringIO.new) } }.to raise_error(DSPyRb::SetupError, refused)
    expect(File.exist?(File.join(File.dirname(uv), "calls.log"))).to be(false)
  end

  it "sets up a glibc Linux, however Ruby names it" do
    uv = Support::StandInUv.place(managed_uv)
    platforms = %w[x86_64-linux aarch64-linux x86_64-linux-gnu]

    platforms.each do |platform|
      stub_const("RUBY_PLATFORM", platform)

      isolated { described_class.setup(out: StringIO.new) }
    end

    expect(Support::StandInUv.calls(uv).count { _1.start_with?("sync") }).to eq(platforms.size)
  end
end

RSpec.describe DSPyRb::Setup::Environment, ".setup, once its own environment is built" do
  include Support::Setups

  it "removes those whose gem folder is gone, keeping its own though its gem folder is gone too" do
    out = StringIO.new
    gone = File.join(root, "ruby-on-dspy-0123", "python")
    stale = planted("0.0.1/0123456789ab/venv", gone)

    stub_const("#{described_class}::PROJECT", gone)
    Support::StandInUv.place(managed_uv)

    isolated { described_class.setup(out:) }

    expect([File.exist?(stale), File.exist?(venv)]).to eq([false, true])
    expect(out.string.lines.last(2)).to eq(
      [
        "ruby-on-dspy setup: the environment is at #{venv}, serving ruby-on-dspy from #{gone}\n",
        "ruby-on-dspy setup: removed #{File.dirname(stale)} (0 MB of files)\n"
      ]
    )
  end
end

RSpec.describe DSPyRb::Setup::Environment, "under a root whose name reads as a pattern" do
  include Support::Setups

  # Read as a glob, `env[2]` matches `env2` and never itself.
  def root
    @root ||= FileUtils.mkdir_p(File.join(Dir.mktmpdir, "env[2]")).first
  end

  after { FileUtils.rm_rf(File.dirname(root)) }

  it "sets up, then finds its Python and the packages it holds" do
    site = File.join(venv, "lib", "python3.12", "site-packages")

    Support::StandInUv.place(managed_uv)

    isolated { described_class.setup(out: StringIO.new) }

    described_class::GROUPS["data"].each { FileUtils.mkdir_p(File.join(site, "#{_1}-1.0.dist-info")) }

    expect(isolated { [described_class.python, described_class.installed?("data")] })
      .to eq([File.join(venv, "bin", "python"), true])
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
    site = File.join(venv, "lib", "python3.12", "site-packages")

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

  it "names the uv command that failed, removing nothing" do
    stale = planted("0.0.1/0123456789ab/venv", File.join(root, "ruby-on-dspy-0123", "python"))

    Support::StandInUv.place(managed_uv)
    ENV["STAND_IN_UV_FAILS"] = "sync"

    expect { isolated { described_class.setup(out:) } }
      .to raise_error(DSPyRb::SetupError, /\A`uv sync --locked .+` failed; its output above says why\z/)

    expect(File.exist?(stale)).to be(true)
  ensure
    ENV.delete("STAND_IN_UV_FAILS")
  end
end

RSpec.describe DSPyRb::Setup::Environment, ".python" do
  include Support::Setups

  # A venv whose Python runs, and whose dspy_rb.pth names `served`.
  def built(served)
    python = File.join(venv, "bin", "python")
    site = File.join(venv, "lib", "python3.12", "site-packages")

    FileUtils.mkdir_p([File.dirname(python), site])
    File.write(python, "#!/bin/sh\n")
    File.chmod(0o755, python)
    File.write(File.join(site, "dspy_rb.pth"), "#{served}\n")
  end

  it "refuses an environment that serves ruby-on-dspy from another folder, naming setup" do
    built("/elsewhere/python")

    isolated do
      expect { described_class.python }.to raise_error(
        DSPyRb::SetupError, %r{serves ruby-on-dspy from /elsewhere/python, not .+: run `ruby-on-dspy setup`}
      )
    end
  end

  it "gives the Python of one that serves this gem's own folder" do
    built(described_class::PROJECT)

    isolated { expect(described_class.python).to eq(File.join(venv, "bin", "python")) }
  end
end
