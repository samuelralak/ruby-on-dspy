# frozen_string_literal: true

RSpec.describe DSPyRb.const_get(:Source) do
  include Support::Programs

  let(:programs) { Support::Programs }

  # Each class as programs.rb writes it, from `class` to its own `end`, joined as DSPy joins them, its keys hidden.
  def written(*names)
    file = File.read(File.join(Support::ROOT, "spec", "support", "programs.rb"))

    names.map { file[/(?<=^    )class #{_1}\b.*?^    end$/m] }.join("\n\n").gsub(/[\w-]+0123456789/, "[hidden]")
  end

  it "reads each signature and sub-module once, its parts first, then the program, keys hidden but no name" do
    parts = [programs::Briefing.new, DSPyRb::ChainOfThought[programs::Brief], DSPyRb::Predict["q -> a"]]
    text = described_class.text(programs::Holding.new(*parts))

    expect(text).to eq(written("Brief", "Briefing", "Holding"))
    expect(text).to include("def key_facts_from_the_search_service", 'api_key = "[hidden]"', "key-value pairs")
  end

  it "keeps a predictor's signature through its copies, a compiled one's and a ReAct's included" do
    copies = [
      compiled(DSPyRb::ChainOfThought[programs::Brief]),
      DSPyRb::Predict[programs::Brief].with_demos([]),
      DSPyRb::ReAct[programs::Brief, tools: [programs::Lookup.new]].with_demos([])
    ]

    expect(copies.map { described_class.text(programs::Holding.new(programs::Echoing.new, _1, programs::Echoing.new)) })
      .to all(eq(written("Echoing", "Brief", "Holding")))
  end

  it "reads none for a program whose class has no source, so DSPy proposes without it, as for Python's" do
    made = Class.new(programs::Holding).new(*Array.new(3) { programs::Briefing.new })

    expect(described_class.text(made)).to be_nil
  end
end

RSpec.describe DSPyRb.const_get(:Source), "given a program holding one of its own class" do
  it "still reads its own class last, though a later part has no source" do
    programs = Support::Programs
    inner = programs::Holding.new(*Array.new(3) { programs::Echoing.new })
    text = described_class.text(programs::Holding.new(inner, programs::Echoing.new, Class.new(programs::Echoing).new))

    expect(text.scan(/^class \w+/)).to eq(["class Echoing", "class Holding"])
  end
end

RSpec.describe DSPyRb.const_get(:Source), "given a file in another encoding" do
  it "reads its class in UTF-8" do
    Dir.mktmpdir do |dir|
      file = File.join(dir, "latin.rb")

      File.binwrite(file, "# encoding: iso-8859-1\nclass Support::Latin < DSPyRb::Module\n  X = \"caf\xE9\"\nend\n")
      load file

      expect(described_class.text(Support::Latin.new)).to end_with(%(X = "café"\nend))
    ensure
      Support.send(:remove_const, :Latin)
    end
  end
end
