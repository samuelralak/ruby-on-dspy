# frozen_string_literal: true

require "tempfile"
require_relative "../support/docs/run"

RSpec.shared_context "with an example to run" do
  # An example in the run's own folder, which the run removes, with the answers each model gives.
  def run(code, answers = { "openai/gpt-4.1-mini" => [{ answer: "Paris" }] }, **)
    described_class.new(written("example.rb", code), answers, **)
  end

  # A file of Ruby in the run's own folder, by its name there.
  def written(name, code)
    file = File.join(Support::CACHES, "docs", name)

    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, "# frozen_string_literal: true\n\n#{code}")
    file
  end

  # A configured model and a call to it for each question, as a page's example makes them.
  def asking(*questions)
    calls = questions.map { %(puts DSPyRb::Predict["question -> answer"].call(question: #{_1.inspect}).answer) }

    "DSPyRb.configure { _1.lm = DSPyRb::LM[\"openai/gpt-4.1-mini\"] }\n\n#{calls.join("\n")}\n"
  end

  # What the process writes to its stderr during the block, a Python it starts included.
  def heard
    file = Tempfile.new("docs-stderr")
    saved = $stderr.dup

    $stderr.reopen(file.path, "w")
    yield
    File.read(file.path)
  ensure
    $stderr.reopen(saved)
    file.close!
  end
end

RSpec.describe Docs::Run, "as an example names its models" do
  include_context "with an example to run"

  it "gives the example the run's DummyLM for the model it names" do
    example = run('puts DSPyRb::LM["openai/gpt-4.1-mini", temperature: 1.0].class', { "openai/gpt-4.1-mini" => [] })

    expect(example.printed).to eq("DSPyRb::DummyLM\n")
  end

  it "gives one DummyLM a model in a run, and another in the next run" do
    first = run("")
    second = run("")

    expect(first.lm("openai/gpt-4.1-mini")).to be(first.lm("openai/gpt-4.1-mini"))
    expect(second.lm("openai/gpt-4.1-mini")).not_to be(first.lm("openai/gpt-4.1-mini"))
  end

  it "builds the LM as the page writes it first, so what Ruby refuses on the page raises in the run" do
    expect { run('DSPyRb::LM["openai/gpt-4.1-mini", temperature: Time.at(0)]').printed }
      .to raise_error(DSPyRb::Error, "DSPyRb::LM's temperature is a Time, which JSON cannot carry")
  end

  it "raises when the example names a model its answers leave out" do
    expect { run('DSPyRb::LM["openai/gpt-4.1"]').printed }.to raise_error(KeyError, %r{"openai/gpt-4\.1"})
  end

  it "leaves LM[] as it is in a spec that runs no example: nothing of the docs' stands before the gem's own" do
    chain = Enumerator.produce(DSPyRb::LM.method(:[])) { _1.super_method || raise(StopIteration) }
    files = chain.map { _1.source_location.first }

    expect(files.grep(%r{/spec/support/docs/})).to be_empty
    expect(files.last).to eq(File.join(Support::ROOT, "lib", "dspy_rb", "clients", "lm.rb"))
  end
end

RSpec.describe Docs::Run, "as it runs an example" do
  include_context "with an example to run"

  it "prints what the model answers, on a Python of the run's own started as the example configures it" do
    printed = run(<<~RUBY).printed
      DSPyRb.configure do |c|
        c.lm = DSPyRb::LM["openai/gpt-4.1-mini"]
        c.env = { "OPENAI_API_KEY" => ENV.fetch("OPENAI_API_KEY") }
      end

      puts DSPyRb::Predict["question -> answer"].call(question: "What is the capital of France?").answer
    RUBY

    expect(printed).to eq("Paris\n")
  end

  it "removes what the example defines, so it stays out of the next" do
    run("Planted = 1\nputs Planted\n", {}).printed

    expect(Object.const_defined?(:Planted)).to be(false)
  end

  it "names a class the example defines as a reader's app does, so a record's class has its own name" do
    expect(run("class Planted; end\n\nputs Planted.name\n", {}).printed).to eq("Planted\n")
  end

  it "keeps what a library the example requires defines, as pp's PP, which a later example needs" do
    library = written("library.rb", "Shelved = 1\n")

    run("require #{library.inspect}\n", {}).printed

    expect(Object.const_defined?(:Shelved)).to be(true)
  ensure
    Object.send(:remove_const, :Shelved) if Object.const_defined?(:Shelved)
  end
end

RSpec.describe Docs::Run, "as it checks what an example leaves at the top" do
  include_context "with an example to run"

  it "fails an example that leaves a method or an instance variable at the top, and removes them for the next" do
    main = TOPLEVEL_BINDING.receiver

    expect { run("def planted; end\n\n@planted = 1\n", {}).printed }
      .to raise_error(/example\.rb leaves planted and @planted at the top/)

    expect([Object.private_method_defined?(:planted), main.instance_variable_defined?(:@planted)]).to eq([false, false])
  end
end

RSpec.describe Docs::Run, "as it loads an example" do
  include_context "with an example to run"

  it "loads the files the example builds on first, as an app's files see each other's classes" do
    base = written("base.rb", "Greeting = \"Paris\"\n")

    expect(run("puts Greeting\n", {}, loads: [base]).printed).to eq("Paris\n")
    expect(Object.const_defined?(:Greeting)).to be(false)
  end
end

RSpec.describe Docs::Run, "as it checks the answers are used" do
  include_context "with an example to run"

  it "fails an example that never calls a model its answers script" do
    expect { run(%(puts "Paris")).printed }
      .to raise_error(%r{example\.rb leaves answers for openai/gpt-4\.1-mini unused\z})
  end

  it "fails an example that leaves an answer of a list unused" do
    answers = { "openai/gpt-4.1-mini" => [{ answer: "Paris" }, { answer: "Madrid" }] }

    expect { run(asking("France?"), answers).printed }
      .to raise_error(/leaves answers for openai/)
  end

  it "takes a text-keyed answer as used when its text is in a prompt the example sends, and fails one that is not" do
    answers = { "openai/gpt-4.1-mini" => { "France" => { answer: "Paris" }, "Spain" => { answer: "Madrid" } } }

    expect(run(asking("France?", "Spain?"), answers).printed).to eq("Paris\nMadrid\n")
    expect { run(asking("France?"), answers).printed }.to raise_error(/leaves answers for openai/)
  end
end

RSpec.describe Docs::Run, "as it runs a priced example" do
  include_context "with an example to run"

  # Each call's cost, as DSPy priced it.
  let(:costs) do
    <<~RUBY
      DSPyRb.configure { _1.lm = DSPyRb::LM["openai/gpt-4.1-mini", temperature: 0.0] }

      DSPyRb.context(on_call: ->(call) { puts format("%.7f", call.cost) }) do
        puts DSPyRb::Predict["question -> answer"].call(question: "What is the capital of France?").answer
      end
    RUBY
  end

  it "sends the page's own model to the stand-in provider, where DSPy prices it from the list it ships" do
    expect(run(costs, priced: true).printed).to eq("0.0000288\nParis\n")
    expect(recorded.map { JSON.parse(_1["body"]).values_at("model", "temperature") }).to eq([["gpt-4.1-mini", 0.0]])
  end

  it "has DSPy price each call at the tokens a real call used, where the fixture names them" do
    expect(run(costs, priced: true, usage: [141, 28]).printed).to eq("0.0001012\nParis\n")
  end

  it "sends each call to the provider afresh, never answered from DSPy's cache" do
    2.times { run(costs, priced: true).printed }

    expect(recorded.size).to eq(1)
  end
end

RSpec.describe Docs::Run, "as it answers a priced example's models" do
  include_context "with an example to run"

  it "answers each model's calls from that model's answers, where the example names several" do
    code = <<~RUBY
      DSPyRb.configure { _1.lm = DSPyRb::LM["openai/gpt-4.1-mini"] }

      strong = DSPyRb::LM["openai/gpt-4.1"]

      puts DSPyRb::Predict["question -> answer", lm: strong].call(question: "France?").answer
      puts DSPyRb::Predict["question -> answer"].call(question: "Spain?").answer
    RUBY
    answers = { "openai/gpt-4.1-mini" => [{ answer: "Madrid" }], "openai/gpt-4.1" => [{ answer: "Paris" }] }

    expect(run(code, answers, priced: true).printed).to eq("Paris\nMadrid\n")
  end

  it "replays an answer given as text as the model wrote it" do
    answers = { "openai/gpt-4.1-mini" => ["<answer>\nParis, on the Seine.\n</answer>"] }

    expect(run(asking("France?"), answers, priced: true).printed).to eq("Paris, on the Seine.\n")
  end
end

RSpec.describe Docs::Run, "as it reports a priced example's tokens" do
  include_context "with an example to run"

  it "reports each call's tokens in turn, cache reads and writes included, where the fixture gives each answer's" do
    code = <<~RUBY
      haiku = DSPyRb::LM["anthropic/claude-haiku-4-5"]
      cached = ->(call) { p call.usage.to_h.values_at(:cached_tokens, :cache_creation_tokens) }

      DSPyRb.context(lm: haiku, on_call: cached) do
        DSPyRb::Predict["question -> answer"].call(question: "France?")
        DSPyRb::Predict["question -> answer"].call(question: "Spain?")
      end
    RUBY
    answers = { "anthropic/claude-haiku-4-5" => [{ answer: "Paris" }, { answer: "Madrid" }] }

    expect(run(code, answers, priced: true, usage: [[50, 5, 0, 700], [50, 5, 700, 0]]).printed)
      .to eq("[0, 700]\n[700, 0]\n")
  end
end

RSpec.describe Docs::Run, "as it checks a priced example's answers" do
  include_context "with an example to run"

  it "fails an example that leaves a scripted answer unused" do
    answers = { "openai/gpt-4.1-mini" => [{ answer: "Paris" }, { answer: "Madrid" }] }

    expect { run(asking("France?"), answers, priced: true).printed }.to raise_error(/leaves answers for openai/)
  end

  it "fails an example that sends more calls than its answers script" do
    expect { run(asking("France?", "Spain?"), priced: true).printed }
      .to raise_error(/sent 2 model calls; its answers script 1/)
  end

  it "refuses answers keyed by text, which the provider's script does not take" do
    answers = { "openai/gpt-4.1-mini" => { "France" => { answer: "Paris" } } }

    expect { run(asking("France?"), answers, priced: true).printed }.to raise_error(/a list of answers/)
  end
end

RSpec.shared_context "with a Jev example to run" do
  include_context "with an example to run"

  # A signature of one Noul on TypeSafe's Jev, as a Jev page declares one, and a call to it for each ticket.
  def assessing(*tickets)
    calls = tickets.map { %(puts assess.call(ticket: #{_1.inspect})[:blocked].probability) }

    <<~RUBY
      # Whether a ticket's customer is blocked.
      class Assess < DSPyRb::Signature
        instructions "A customer's support ticket."

        input :ticket, String, desc: "The ticket, as the customer wrote it"

        output :blocked, DSPyRb::Types::Noul[true => "Can't use the shop"], desc: "Is the customer blocked?"
      end

      assess = DSPyRb::Predict[Assess, lm: DSPyRb::LM["typesafe:jev-latest"]]

      #{calls.join("\n")}
    RUBY
  end

  # Each request the stand-in got, by its path and the ticket in its state.
  def sent
    Support.recorded.map { [_1["path"], JSON.parse(_1["body"]).dig("state", "inputs", "ticket")] }
  end

  # Jev's answers, each a Noul's probability of yes, in order or keyed by text.
  def blocked(given)
    answer = ->(noul) { { blocked: { noul: } } }

    { "typesafe:jev-latest" => given.is_a?(Hash) ? given.transform_values(&answer) : given.map(&answer) }
  end
end

RSpec.describe Docs::Run, "as it sends a Jev example's calls" do
  include_context "with a Jev example to run"

  it "sends the page's Jev to the stand-in TypeSafe provider, which gets Jev's request and answers in Jev's fields" do
    printed = run(assessing("Checkout is down."), blocked([0.64])).printed

    expect(sent).to eq([["/v1/systemone", "Checkout is down."]])
    expect(printed).to eq("0.64\n")
  end

  it "answers Jev's calls in order where its answers are a list, each sent afresh, never from DSPy's cache" do
    expect(run(assessing("Checkout is down.", "Checkout is down."), blocked([0.9, 0.8])).printed).to eq("0.9\n0.8\n")
    expect(sent).to eq([["/v1/systemone", "Checkout is down."]] * 2)
  end
end

RSpec.describe Docs::Run, "as it answers a Jev example's calls" do
  include_context "with a Jev example to run"

  it "answers each Jev call that holds a key's text, where its answers are keyed by text, in any order" do
    tickets = ["Checkout is down.", "Add dark mode.", "Checkout is down."]

    expect(run(assessing(*tickets), blocked("dark mode" => 0.1, "down" => 0.9)).printed).to eq("0.9\n0.1\n0.9\n")
    expect(sent.map(&:last)).to eq(tickets)
  end

  it "gives the page's other models their DummyLMs, beside Jev at the stand-in" do
    answers = { "openai/gpt-4.1-mini" => [{ answer: "Paris" }], **blocked([0.64]) }

    expect(run("#{asking("France?")}#{assessing("Checkout is down.")}", answers).printed).to eq("Paris\n0.64\n")
    expect(sent).to eq([["/v1/systemone", "Checkout is down."]])
  end
end

RSpec.describe Docs::Run, "as it checks a Jev example's answers" do
  include_context "with a Jev example to run"

  it "fails an example that leaves a Jev answer unsent, of a list or keyed by text" do
    [blocked([0.9, 0.1]), blocked("down" => 0.9, "dark mode" => 0.1)].each do |answers|
      expect { run(assessing("Checkout is down."), answers).printed }
        .to raise_error(/leaves answers for typesafe:jev-latest unused\z/)

      expect(sent).to eq([["/v1/systemone", "Checkout is down."]])
    end
  end

  it "raises when the example names a Jev its answers leave out, never replaying another example's answers" do
    run(assessing("Checkout is down."), blocked("down" => 0.9)).printed

    expect { run(assessing("Checkout is down."), {}).printed }.to raise_error(KeyError, /"typesafe:jev-latest"/)
  end
end

RSpec.describe Docs::Run, "as it runs an example that writes a file" do
  include_context "with an example to run"

  it "runs it in a folder of its own, removed after, so what it writes stays out of the repo" do
    folder = run(%(File.write("written.json", "[]")\nputs Dir.pwd\n), {}).printed.chomp

    expect([folder == Dir.pwd, File.exist?(folder), File.exist?("written.json")]).to eq([false, false, false])
  ensure
    FileUtils.rm_f("written.json")
  end
end

RSpec.describe Docs::Run, "as it runs a quiet example" do
  include_context "with an example to run"

  # A predictor scored with DSPy's progress bar, which DSPy's process writes to the app's stderr.
  let(:scored) do
    <<~RUBY
      DSPyRb.configure { _1.lm = DSPyRb::LM["openai/gpt-4.1-mini"] }

      devset = [DSPyRb::Example[question: "Capital of France?", answer: "Paris"].with_inputs(:question)]

      DSPyRb::Evaluate[devset:, metric: ->(*) { 1 }, display_progress: true].call(DSPyRb::Predict["question -> answer"])
    RUBY
  end

  it "keeps its Python's output off the run's stderr, and gives stderr back after it" do
    output = heard do
      run(scored, quiet: true).printed
      warn "after"
    end

    expect(output).to eq("after\n")
  end

  it "leaves a plain example's Python output on the run's stderr, so a warning still shows" do
    expect(heard { run(scored).printed }).to include("Average Metric")
  end
end

RSpec.describe Docs::Run, "after a run" do
  include_context "with an example to run"

  it "puts back the gem's settings, the environment's keys and $stdout, whatever the example sets or raises" do
    settings = DSPyRb.config.to_h
    key = ENV.fetch("OPENAI_API_KEY", nil)
    out = $stdout

    # The shell's own key, if any, which the run sets aside for the specs' made-up one.
    ENV["OPENAI_API_KEY"] = "the shell's key"
    code = <<~RUBY
      DSPyRb.configure do |c|
        c.lm = DSPyRb::LM["openai/gpt-4.1-mini"]
        c.threads = 3
        c.env = { "OPENAI_API_KEY" => ENV.fetch("OPENAI_API_KEY") }
      end

      raise ArgumentError, "planted"
    RUBY

    expect { run(code).printed }.to raise_error(ArgumentError, "planted")
    expect(DSPyRb.config.to_h).to eq(settings)
    expect(ENV.fetch("OPENAI_API_KEY")).to eq("the shell's key")
    expect($stdout).to be(out)
  ensure
    ENV["OPENAI_API_KEY"] = key
  end
end

RSpec.describe Docs::Run, "choosing what to run" do
  it "runs every Ruby example but the Helpdesk app's copies and the tests a page shows, which run as tests" do
    Dir.mktmpdir("ruby-on-dspy-examples-") do |folder|
      %w[a.rb b/c.rb b/c_test.rb helpdesk/chapter-1/app/models/ticket.rb helpdesk/tags.yml].each do |path|
        FileUtils.mkdir_p(File.join(folder, File.dirname(path)))
        File.write(File.join(folder, path), "")
      end

      expect(described_class.examples(folder)).to eq(%w[a.rb b/c.rb])
    end
  end
end
