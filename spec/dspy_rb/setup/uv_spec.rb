# frozen_string_literal: true

RSpec.describe DSPyRb::Setup::Uv, ".fetch" do
  include Support::Setups

  def fetched = Support::StandInUv.serving(releases) { described_class.fetch(_1, into: managed_uv) }

  it "fetches the pinned release for this machine, checks its checksum, and places it" do
    Support::StandInUv.release(releases)

    expect(fetched).to eq(managed_uv)
    expect(described_class.version(managed_uv)).to eq(described_class::RELEASE)
    expect(Dir.children(File.dirname(managed_uv))).to eq(["uv"])
  end

  it "refuses a release that does not match its published checksum, placing nothing" do
    Support::StandInUv.release(releases, checksum: "0" * 64)

    expect { fetched }.to raise_error(DSPyRb::SetupError, /does not match its published checksum/)
    expect(File.exist?(File.dirname(managed_uv))).to be(false)
  end

  it "names the address a missing release answered from" do
    FileUtils.mkdir_p(releases)

    expect { fetched }.to raise_error(DSPyRb::SetupError, %r{/#{described_class::RELEASE}/uv-.+\.tar\.gz answered 404})
  end

  it "refuses an archive that holds no uv" do
    Support::StandInUv.release(releases, binary: false)

    expect { fetched }.to raise_error(DSPyRb::SetupError, %r{the uv archive holds no uv-.+/uv})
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
