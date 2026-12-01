# frozen_string_literal: true

RSpec.describe DSPyRb::Setup::Stale, ".remove" do
  include Support::Setups

  let(:out) { StringIO.new }

  let(:gone) { File.join(root, "ruby-on-dspy-0123", "python") }

  it "removes each in either layout, and its emptied version folder, naming it and its files' size" do
    stale = planted("0.0.2/0123456789ab/venv", gone)

    planted("0.0.1/aaaaaaaaaaaa/venv", File.join(Support::ROOT, "python"))
    planted("0.0.1/venv", gone)
    File.write(File.join(stale, "own"), "x" * 2_000_000)
    described_class.remove(root, built: venv, out:)

    expect([Dir.children(File.join(root, "0.0.1")), Dir.exist?(File.join(root, "0.0.2"))])
      .to eq([["aaaaaaaaaaaa"], false])
    expect(out.string).to eq(
      "ruby-on-dspy setup: removed #{root}/0.0.1/venv (0 MB of files)\n" \
      "ruby-on-dspy setup: removed #{root}/0.0.2/0123456789ab (2 MB of files)\n"
    )
  end

  it "reads the root as a folder, never as a pattern that reaches another" do
    own = planted("0.0.1/0123456789ab/venv", gone, under: File.join(root, "env[2]"))
    sibling = planted("0.0.1/0123456789ab/venv", File.join(Support::ROOT, "python"), under: File.join(root, "env2"))

    described_class.remove(File.join(root, "env[2]"), built: venv, out:)

    expect([File.exist?(own), File.exist?(sibling)]).to eq([false, true])
  end
end

RSpec.describe DSPyRb::Setup::Stale, ".remove, of what it keeps quietly" do
  include Support::Setups

  it "keeps one with no dspy_rb.pth, the one just built, and the shared Python and uv" do
    out = StringIO.new
    gone = File.join(root, "ruby-on-dspy-0123", "python")

    kept = [
      planted("0.0.1/aaaaaaaaaaaa/venv", nil),
      planted("0.0.1/bbbbbbbbbbbb/venv", gone),
      planted("python/venv", gone),
      planted("python/cpython-3.12/venv", gone),
      planted("uv/venv", gone)
    ]

    described_class.remove(root, built: kept[1], out:)

    expect(kept.reject { File.exist?(_1) }).to be_empty
    expect(out.string).to be_empty
  end
end

RSpec.describe DSPyRb::Setup::Stale, ".remove, of what it cannot judge" do
  include Support::Setups

  let(:out) { StringIO.new }

  it "keeps one whose dspy_rb.pth is empty, relative, holds a NUL or two lines, naming each" do
    odd = ["", "relative/python", "/gone\0/python", "/gone/python\n/other/python"].map.with_index do |served, at|
      File.dirname(planted("0.0.1/#{at.to_s * 12}/venv", served))
    end

    described_class.remove(root, built: venv, out:)

    expect(odd.reject { File.exist?(_1) }).to be_empty
    expect(out.string)
      .to eq(odd.map { "ruby-on-dspy setup: kept #{_1}: its dspy_rb.pth names no absolute folder\n" }.join)
  end

  it "keeps one whose dspy_rb.pth it cannot read, or whose gem folder it cannot look up, naming why" do
    unread = planted("0.0.1/aaaaaaaaaaaa/venv", File.join(root, "ruby-on-dspy-0123", "python"))
    unseen = planted("0.0.1/bbbbbbbbbbbb/venv", File.join(root, "locked", "python"))

    allow(File).to receive(:binread).and_raise(Errno::EACCES, "dspy_rb.pth")
    allow(File).to receive(:binread).with(a_string_starting_with(unseen)).and_call_original
    allow(File).to receive(:stat).and_call_original
    allow(File).to receive(:stat).with(File.join(root, "locked", "python")).and_raise(Errno::EACCES, "locked")
    described_class.remove(root, built: venv, out:)

    expect([File.exist?(unread), File.exist?(unseen)]).to eq([true, true])
    expect(out.string).to eq(
      "ruby-on-dspy setup: kept #{File.dirname(unread)}: Permission denied\n" \
      "ruby-on-dspy setup: kept #{File.dirname(unseen)}: Permission denied\n"
    )
  end
end

RSpec.describe DSPyRb::Setup::Stale, ".remove, of one whose gem copy went with the folder that held it" do
  include Support::Setups

  it "keeps it, as that may be an unmounted volume, and says how to judge it" do
    out = StringIO.new
    held = planted("0.0.1/0123456789ab/venv", File.join(root, "Volumes", "SSD", "ruby-on-dspy-0123", "python"))

    described_class.remove(root, built: venv, out:)

    expect(File.exist?(held)).to be(true)
    expect(out.string).to eq(
      "ruby-on-dspy setup: kept #{File.dirname(held)}: the folder that held its gem is gone; " \
      "delete it if that Ruby or app is gone for good\n"
    )
  end
end

RSpec.describe DSPyRb::Setup::Stale, ".remove, of one it cannot remove" do
  include Support::Setups

  it "names it and goes on to the next" do
    out = StringIO.new
    gone = File.join(root, "ruby-on-dspy-0123", "python")
    stuck = File.dirname(planted("0.0.1/aaaaaaaaaaaa/venv", gone))
    after = planted("0.0.1/bbbbbbbbbbbb/venv", gone)

    allow(FileUtils).to receive(:rm_r).and_call_original
    allow(FileUtils).to receive(:rm_r).with(stuck).and_raise(Errno::EACCES, stuck)
    described_class.remove(root, built: venv, out:)

    expect(File.exist?(after)).to be(false)
    expect(out.string).to start_with("ruby-on-dspy setup: kept #{stuck}: Permission denied\n")
  end

  it "names one it removed once, though it cannot tidy its version folder" do
    out = StringIO.new
    stale = File.dirname(planted("0.0.1/0123456789ab/venv", File.join(root, "ruby-on-dspy-0123", "python")))

    allow(Dir).to receive(:empty?).and_raise(Errno::EACCES)
    described_class.remove(root, built: venv, out:)

    expect(out.string).to eq("ruby-on-dspy setup: removed #{stale} (0 MB of files)\n")
  end
end

RSpec.describe DSPyRb::Setup::Stale, ".remove, racing another setup's removal" do
  include Support::Setups

  it "passes over one another setup removed first or is building in, quietly, and goes on" do
    out = StringIO.new
    gone = File.join(root, "ruby-on-dspy-0123", "python")
    first = File.dirname(planted("0.0.1/aaaaaaaaaaaa/venv", gone))
    busy = File.dirname(planted("0.0.1/bbbbbbbbbbbb/venv", gone))
    after = File.dirname(planted("0.0.1/cccccccccccc/venv", gone))

    allow(FileUtils).to receive(:rm_r).and_wrap_original do |original, folder, **options|
      raise Errno::ENOTEMPTY, folder if folder == busy

      original.call(folder, **options)
      raise Errno::ENOENT, folder if folder == first
    end

    described_class.remove(root, built: venv, out:)

    expect(out.string).to eq("ruby-on-dspy setup: removed #{after} (0 MB of files)\n")
  end
end

RSpec.describe DSPyRb::Setup::Stale, ".remove, racing another setup's build" do
  include Support::Setups

  it "keeps one whose gem folder came back before its removal, and a version folder that filled meanwhile" do
    out = StringIO.new
    gone = File.join(root, "ruby-on-dspy-0123", "python")
    back = planted("0.0.1/aaaaaaaaaaaa/venv", gone)
    stale = File.dirname(planted("0.0.2/0123456789ab/venv", File.join(root, "ruby-on-dspy-4567", "python")))

    allow(Find).to receive(:find).and_wrap_original do |original, folder|
      FileUtils.mkdir_p(gone)
      original.call(folder)
    end

    allow(Dir).to receive(:empty?).and_return(true)
    FileUtils.mkdir_p(File.join(root, "0.0.2", "fedcba987654"))
    described_class.remove(root, built: venv, out:)

    expect([File.exist?(back), Dir.exist?(File.join(root, "0.0.2"))]).to eq([true, true])
    expect(out.string).to eq("ruby-on-dspy setup: removed #{stale} (0 MB of files)\n")
  end
end

RSpec.describe DSPyRb::Setup::Stale, ".remove, near symlinks" do
  include Support::Setups

  it "never follows one out of the root" do
    outside = Dir.mktmpdir
    gone = File.join(root, "ruby-on-dspy-0123", "python")
    away = planted("0123456789ab/venv", gone, under: outside)
    version = File.join(root, "0.0.1")
    digest = File.join(root, "0.0.3", "0123456789ab")

    FileUtils.mkdir_p(File.dirname(digest))
    File.symlink(outside, version)
    File.symlink(File.join(outside, "0123456789ab"), digest)
    File.symlink(outside, File.join(planted("0.0.2/0123456789ab/venv", gone), "outside"))
    described_class.remove(root, built: venv, out: StringIO.new)

    expect([File.exist?(away), File.symlink?(version), File.symlink?(digest), Dir.exist?(File.join(root, "0.0.2"))])
      .to eq([true, true, true, false])
  ensure
    FileUtils.rm_rf(outside)
  end
end
