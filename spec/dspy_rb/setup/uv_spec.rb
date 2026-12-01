# frozen_string_literal: true

RSpec.describe DSPyRb::Setup::Uv, ".fetch" do
  include Support::Setups

  def fetched(checksums)
    Support::StandInUv.serving(releases) { described_class.fetch(_1, into: managed_uv, checksums:) }
  end

  it "fetches the pinned release for this machine, checks it against the gem's own checksum, and places it" do
    pins = Support::StandInUv.release(releases)

    expect(fetched(pins)).to eq(managed_uv)
    expect(described_class.version(managed_uv)).to eq(described_class::RELEASE)
    expect(Dir.children(File.dirname(managed_uv))).to eq(["uv"])
  end

  it "refuses an archive the gem does not pin, though the release agrees, and a machine it pins none for" do
    Support::StandInUv.release(releases)

    expect { fetched(described_class::CHECKSUMS) }
      .to raise_error(DSPyRb::SetupError, /uv-.+\.tar\.gz is not the uv 0\.9\.5 this gem pins/)

    expect(File.exist?(File.dirname(managed_uv))).to be(false)
    expect { fetched({}) }.to raise_error(DSPyRb::SetupError, /pins no uv 0\.9\.5 binary for #{Support::StandInUv.target}/)
  end
end

RSpec.describe DSPyRb::Setup::Uv, "CHECKSUMS" do
  it "pins a checksum for every machine ruby-on-dspy sets up on" do
    expect(described_class::CHECKSUMS.keys).to contain_exactly(
      "aarch64-apple-darwin",
      "x86_64-apple-darwin",
      "aarch64-unknown-linux-gnu",
      "x86_64-unknown-linux-gnu",
      "aarch64-unknown-linux-musl",
      "x86_64-unknown-linux-musl"
    )
    expect(described_class::CHECKSUMS.values).to all(match(/\A\h{64}\z/))
  end
end

RSpec.describe DSPyRb::Setup::Uv, ".fetch when a fetch or an archive fails" do
  include Support::Setups

  def fetched(checksums)
    Support::StandInUv.serving(releases) { described_class.fetch(_1, into: managed_uv, checksums:) }
  end

  it "names the address a missing release answered from" do
    FileUtils.mkdir_p(releases)

    expect { fetched(Support::StandInUv.target => "0" * 64) }
      .to raise_error(DSPyRb::SetupError, %r{/#{described_class::RELEASE}/uv-.+\.tar\.gz answered 404})
  end

  it "turns a connection that fails into a SetupError naming the address" do
    pins = { Support::StandInUv.target => "0" * 64 }

    expect { described_class.fetch("http://127.0.0.1:1", into: managed_uv, checksums: pins) }
      .to raise_error(DSPyRb::SetupError, %r{\Ahttp://127\.0\.0\.1:1/.+ could not be fetched \(Errno::ECONNREFUSED})
  end

  it "refuses an archive that holds no uv, or cannot be read" do
    expect { fetched(Support::StandInUv.release(releases, binary: false)) }
      .to raise_error(DSPyRb::SetupError, %r{the uv archive holds no uv-.+/uv})

    expect { fetched(Support::StandInUv.release(releases, archive: "not a gzip")) }
      .to raise_error(DSPyRb::SetupError, /the uv archive cannot be read \(Zlib::GzipFile::Error/)
  end
end

RSpec.describe DSPyRb::Setup::Uv, ".found" do
  include Support::Setups

  it "takes the PATH's uv at the pinned release or later, else the managed one, else none" do
    current = Support::StandInUv.place(File.join(root, "current", "uv"))
    old = Support::StandInUv.place(File.join(root, "old", "uv"), "0.9.4")

    Support::StandInUv.place(managed_uv)

    with_path(File.dirname(current)) { expect(described_class.found(managed_uv)).to eq(current) }

    with_path(File.dirname(old)) { expect(described_class.found(managed_uv)).to eq(managed_uv) }

    with_path(File.dirname(old)) { expect(described_class.found(File.join(root, "none", "uv"))).to be_nil }
  end

  it "gives no version for a program that does not run" do
    expect(described_class.version("/usr/bin/false")).to be_nil
  end
end
