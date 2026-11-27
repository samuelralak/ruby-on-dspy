# frozen_string_literal: true

require "rbconfig"
require "tempfile"

RSpec.describe DSPyRb::Runtime::Child, "stopped" do
  # A process that says it is ready, then sleeps; with `stubborn`, it ignores TERM. It holds none of the spec's own
  # outputs, so a stop that fails leaves the run able to end.
  def sleeper(stubborn:)
    reader, writer = IO.pipe
    body = "#{'trap("TERM") {}; ' if stubborn}$stdout.puts(:ready); $stdout.flush; sleep"
    pid = Process.spawn(RbConfig.ruby, "-e", body, out: writer, err: File::NULL)

    writer.close
    Support.line(reader)
    pid
  end

  it "TERMs one still running after its wait, KILLs one that ignores TERM, and reaps both" do
    pids = [sleeper(stubborn: false), sleeper(stubborn: true)]

    pids.each { described_class.new(_1, stop_wait: 0.2).stop }

    expect(pids.map { running?(_1) }).to eq([false, false])
  ensure
    # Stopped here by pid when the stop under test left one running.
    pids&.select { running?(_1) }&.each { Process.kill("KILL", _1) }
  end
end

RSpec.describe DSPyRb::Runtime::Child, "spawned" do
  it "runs Python isolated, so no module on PYTHONPATH or in the working folder loads" do
    Dir.mktmpdir do |folder|
      marker = File.join(folder, "loaded")

      File.write(File.join(folder, "sitecustomize.py"), "open(#{marker.inspect}, 'w').close()\n")

      fresh_python(env: Support::KEYS.merge("PYTHONPATH" => folder)) do
        Dir.chdir(folder) { DSPyRb::Runtime::Registry.current }
      end

      expect(File.exist?(marker)).to be(false)
    end
  end
end

RSpec.describe DSPyRb::Runtime::Child, "spawned with DSPy's logging" do
  # What the spawned Python wrote to stderr while the block ran, its own exit included.
  def logged
    saved = $stderr.dup

    Tempfile.create("stderr") do |file|
      $stderr.reopen(file)
      yield
      DSPyRb::Runtime::Registry.shutdown(0)
      $stderr.reopen(saved)
      File.read(file.path)
    end
  ensure
    $stderr.reopen(saved)
  end

  def evaluated
    script({ fields: { answer: "Paris" } })

    devset = [DSPyRb::Example[question: "Capital of France?"].with_inputs(:question)]

    DSPyRb::Evaluate[devset:, metric: ->(*) { 1 }].call(DSPyRb::Predict["question -> answer"])
  end

  it "has DSPy log as it does by default, its evaluate's average among the lines" do
    expect(DSPyRb.settings[:logging].default).to be(true)
    expect(fresh_python(lm: Support.openai, logging: true) { logged { evaluated } }).to include("Average Metric: 1 / 1")
  end

  it "silences DSPy's logs when the setting is off" do
    expect(fresh_python(lm: Support.openai, logging: false) { logged { evaluated } }).to eq("")
  end
end
