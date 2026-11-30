# frozen_string_literal: true

RSpec.describe DSPyRb::Setup::Stale, ".remove" do
  include Support::Setups

  let(:out) { StringIO.new }

  let(:gone) { File.join(root, "gone") }

  it "removes each in either layout, and its emptied version folder, naming it and the space freed" do
    stale = planted("0.0.2/0123456789ab/venv", gone)

    planted("0.0.1/aaaaaaaaaaaa/venv", File.join(Support::ROOT, "python"))
    planted("0.0.1/venv", gone)
    File.write(File.join(stale, "own"), "x" * 2_000_000)
    File.write(File.join(root, "cached"), "x" * 3_000_000)
    File.link(File.join(root, "cached"), File.join(stale, "linked"))
    described_class.remove(root, built: venv, out:)

    expect([Dir.children(File.join(root, "0.0.1")), Dir.exist?(File.join(root, "0.0.2"))])
      .to eq([["aaaaaaaaaaaa"], false])
    expect(out.string).to eq(
      "dspy-rb setup: removed #{root}/0.0.1/venv, whose gem folder #{gone} is gone, freeing 0 MB\n" \
      "dspy-rb setup: removed #{root}/0.0.2/0123456789ab, whose gem folder #{gone} is gone, freeing 2 MB\n"
    )
  end
end

RSpec.describe DSPyRb::Setup::Stale, ".remove, of what it keeps" do
  include Support::Setups

  it "keeps one whose dspy_rb.pth is missing or empty, the one just built, and the shared Python and uv" do
    out = StringIO.new
    gone = File.join(root, "gone")

    kept = [
      planted("0.0.1/aaaaaaaaaaaa/venv", nil),
      planted("0.0.1/bbbbbbbbbbbb/venv", ""),
      planted("0.0.1/cccccccccccc/venv", gone),
      planted("python/venv", gone),
      planted("python/cpython-3.12/venv", gone),
      planted("uv/venv", gone)
    ]

    described_class.remove(root, built: kept[2], out:)

    expect(kept.reject { File.exist?(_1) }).to be_empty
    expect(out.string).to be_empty
  end
end

RSpec.describe DSPyRb::Setup::Stale, ".remove, near symlinks" do
  include Support::Setups

  it "never follows one out of the root" do
    outside = Dir.mktmpdir
    away = planted("0123456789ab/venv", File.join(root, "gone"), under: outside)

    File.symlink(outside, File.join(root, "0.0.1"))
    File.symlink(outside, File.join(planted("0.0.2/0123456789ab/venv", File.join(root, "gone")), "outside"))
    described_class.remove(root, built: venv, out: StringIO.new)

    expect([File.exist?(away), Dir.exist?(File.join(root, "0.0.2"))]).to eq([true, false])
  ensure
    FileUtils.rm_rf(outside)
  end
end
