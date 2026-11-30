# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Around do
  it "runs the code inside each hook, the outermost first, giving what the code gives, not what a hook does" do
    order = []

    hook = lambda do |name|
      lambda do |&run|
        order << "#{name} in"
        run.call
        order << "#{name} out"
      end
    end

    given = described_class.run([hook[:outer], hook[:inner]]) { order << :code and "answer" }

    expect([given, order]).to eq(["answer", ["outer in", "inner in", :code, "inner out", "outer out"]])
  end

  it "gives a hook's own value where it rescued what the code raised, as plain Ruby does" do
    rescuing = lambda do |&run|
      run.call
    rescue IOError
      "fallback"
    end

    expect(described_class.run([rescuing]) { raise IOError, "down" }).to eq("fallback")
  end
end

RSpec.describe DSPyRb::Execution::Around, "guarded, as a gate's code is" do
  it "raises what the code raised, of any kind, though a hook rescued it and returned" do
    rescuing = lambda do |&run|
      run.call
    rescue StandardError, ScriptError
      "fallback"
    end

    expect { described_class.guarded([rescuing]) { raise NotImplementedError, "no budget class" } }
      .to raise_error(NotImplementedError, "no budget class")
  end

  it "gives what the code gives where it raised nothing" do
    expect(described_class.guarded([->(&run) { run.call }]) { "answer" }).to eq("answer")
  end
end

RSpec.describe DSPyRb::Execution::Around, "around a hook that runs its block other than once" do
  it "fails the code a hook never runs, with the gem's own error" do
    skipping = ->(&_run) { "skipped" }

    expect { described_class.run([skipping]) { raise "never run" } }
      .to raise_error(DSPyRb::Error, "an around hook did not run its block")
  end

  it "fails a second run of the code with the gem's own error, so the code runs once" do
    runs = 0

    twice = lambda do |&run|
      run.call
      run.call
    end

    expect { described_class.run([twice]) { runs += 1 } }
      .to raise_error(DSPyRb::Error, "an around hook ran its block twice")

    expect(runs).to eq(1)
  end
end
