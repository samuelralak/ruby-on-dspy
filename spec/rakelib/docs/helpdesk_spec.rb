# frozen_string_literal: true

require_relative "../../../rakelib/docs/helpdesk"
require_relative "../../support/docs/tagged_app"

RSpec.shared_context "with a tagged app to copy from" do
  around { |example| Dir.mktmpdir("ruby-on-dspy-helpdesk-") { |folder| (@folder = folder) && example.run } }

  let(:app) do
    Docs::TaggedApp.made(File.join(@folder, "app")).tap do |app|
      app.tag("chapter-1", "app/models/ticket.rb" => "one\n", "Gemfile" => "gem\n")
      app.tag("chapter-2", "app/models/ticket.rb" => "two\n")
    end
  end

  let(:root) { File.join(@folder, "repo") }

  def copied(listed)
    FileUtils.mkdir_p(File.join(root, described_class::COPIES))
    File.write(File.join(root, described_class::TAGS), YAML.dump(listed))
    described_class.copy(app.folder, root:)
  end

  def copy(path)
    File.join(root, described_class::COPIES, path)
  end
end

RSpec.describe Docs::Helpdesk, "copying" do
  include_context "with a tagged app to copy from"

  it "copies each listed file as its tag holds it, and records each tag's commit beside the paths" do
    listed = %w[chapter-1 chapter-2].to_h { [_1, { "paths" => ["app/models/ticket.rb"] }] }

    copied(listed)

    expect(%w[chapter-1 chapter-2].map { File.read(copy("#{_1}/app/models/ticket.rb")) }).to eq(%W[one\n two\n])
    expect(YAML.safe_load_file(File.join(root, described_class::TAGS)))
      .to eq(listed.to_h { |tag, paths| [tag, { "commit" => app.commit(tag), **paths }] })
  end

  it "removes a copy no longer listed, so no page shows a file the tag dropped" do
    copied("chapter-1" => { "paths" => ["app/models/ticket.rb", "Gemfile"] })
    copied("chapter-1" => { "paths" => ["app/models/ticket.rb"] })

    expect(File.exist?(copy("chapter-1/Gemfile"))).to be(false)
  end

  it "refuses a path its tag does not hold, naming both" do
    expect { copied("chapter-2" => { "paths" => ["Gemfile.lock"] }) }.to raise_error(/chapter-2:Gemfile\.lock/)
  end
end

RSpec.describe Docs::Helpdesk, "reading the tags" do
  include_context "with a tagged app to copy from"

  # Git reads a short name as refs/chapter-1 before refs/tags/chapter-1.
  it "copies from the tag, never another ref of the same name" do
    app.git("update-ref", "refs/chapter-1", "chapter-2")

    copied("chapter-1" => { "paths" => ["app/models/ticket.rb"] })

    expect(File.read(copy("chapter-1/app/models/ticket.rb"))).to eq("one\n")
    expect(YAML.safe_load_file(File.join(root, described_class::TAGS)).dig("chapter-1", "commit"))
      .to eq(app.commit("refs/tags/chapter-1"))
  end

  it "reads what git prints, never the warnings it writes beside it" do
    app.git("branch", "chapter-1", "chapter-2")

    expect(described_class.git(app.folder, "show", "chapter-1:app/models/ticket.rb")).to eq("one\n")
  end
end
