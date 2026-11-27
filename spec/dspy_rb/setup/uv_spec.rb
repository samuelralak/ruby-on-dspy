# frozen_string_literal: true

RSpec.describe DSPyRb::Setup::Uv do
  let(:folder) { Dir.mktmpdir }

  let(:into) { File.join(folder, "managed", "uv") }

  after { FileUtils.rm_rf(folder) }

  def with_path(*directories)
    saved = ENV.fetch("PATH")

    ENV["PATH"] = [*directories, "/usr/bin", "/bin"].join(File::PATH_SEPARATOR)
    yield
  ensure
    ENV["PATH"] = saved
  end

  def releases = File.join(folder, "releases")

  it "fetches the pinned release for this machine, checks its checksum, and places it" do
    Support::StandInUv.release(releases)

    path = Support::StandInUv.serving(releases) { described_class.fetch(_1, into:) }

    expect(path).to eq(into)
    expect(described_class.version(into)).to eq(described_class::RELEASE)
    expect(Dir.children(File.dirname(into))).to eq(["uv"])
  end

  it "refuses a release that does not match its published checksum, placing nothing" do
    Support::StandInUv.release(releases, checksum: "0" * 64)

    expect { Support::StandInUv.serving(releases) { described_class.fetch(_1, into:) } }
      .to raise_error(DSPyRb::SetupError, /does not match its published checksum/)

    expect(File.exist?(File.dirname(into))).to be(false)
  end

  it "names the address a missing release answered from" do
    FileUtils.mkdir_p(releases)

    expect { Support::StandInUv.serving(releases) { described_class.fetch(_1, into:) } }
      .to raise_error(DSPyRb::SetupError, %r{/#{described_class::RELEASE}/uv-.+\.tar\.gz answered 404})
  end

  it "refuses an archive that holds no uv" do
    Support::StandInUv.release(releases, binary: false)

    expect { Support::StandInUv.serving(releases) { described_class.fetch(_1, into:) } }
      .to raise_error(DSPyRb::SetupError, %r{the uv archive holds no uv-.+/uv})
  end

  it "takes the PATH's uv at the pinned release or later, else the managed one, else none" do
    current = Support::StandInUv.place(File.join(folder, "current", "uv"))
    old = Support::StandInUv.place(File.join(folder, "old", "uv"), "0.9.4")
    managed = Support::StandInUv.place(File.join(folder, "managed", "uv"))

    with_path(File.dirname(current)) { expect(described_class.found(managed)).to eq(current) }

    with_path(File.dirname(old)) { expect(described_class.found(managed)).to eq(managed) }

    with_path(File.dirname(old)) { expect(described_class.found(File.join(folder, "none", "uv"))).to be_nil }
  end

  it "gives no version for a program that does not run" do
    expect(described_class.version("/usr/bin/false")).to be_nil
  end
end
