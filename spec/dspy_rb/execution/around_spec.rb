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

  it "fails the code a hook never runs, with the gem's own error" do
    skipping = ->(&_run) { "skipped" }

    expect { described_class.run([skipping]) { raise "never run" } }
      .to raise_error(DSPyRb::Error, "an around hook did not run its block")
  end
end
