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

  it "raises what the code raised, though a hook rescued it and returned" do
    rescuing = lambda do |&run|
      run.call
    rescue StandardError
      "rescued"
    end

    expect { described_class.run([rescuing]) { raise IOError, "over budget" } }.to raise_error(IOError, "over budget")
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
