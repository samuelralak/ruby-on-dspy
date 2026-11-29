# frozen_string_literal: true

require "open3"
require "rbconfig"

RSpec.describe DSPyRb::Runtime::Attachment, "forked" do
  let(:host) { Support.completing_host }

  around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

  # What a forked child's first call ended with.
  def child_call
    reader, writer = IO.pipe
    child = fork { writer.puts(first_call) }

    writer.close
    Process.kill("KILL", child) unless reader.wait_readable(10)
    Process.wait(child)
    reader.read.chomp
  end

  def first_call
    DSPyRb::Predict["question -> answer"].call(question: "?").answer
  rescue DSPyRb::Error => e
    "#{e.class}: #{e.message}"
  end

  it "refuses in a child forked after the parent attached, which never writes to the parent's ends" do
    DSPyRb::Predict["question -> answer"].call(question: "?")

    expect(child_call).to eq("DSPyRb::SetupError: attach mode does not survive fork; spawn instead")
    expect(Support.calls_asked(host).size).to eq(1)
  end

  it "refuses in a child forked before the parent's first call, and leaves the parent attached" do
    expect(child_call).to eq("DSPyRb::SetupError: attach mode does not survive fork; spawn instead")
    expect(DSPyRb::Predict["question -> answer"].call(question: "?").answer).to eq("ok")
  end
end

RSpec.describe DSPyRb::Runtime::Attachment, "attaching" do
  it "makes the host's ends close-on-exec, so a process started here never holds them" do
    host = Support.completing_host
    ends = host.attach.split(",").map { IO.for_fd(Integer(_1), autoclose: false) }

    ends.each { _1.close_on_exec = false }

    fresh_python(attach: host.attach) do
      DSPyRb::Runtime::Registry.current

      expect(ends.map(&:close_on_exec?)).to eq([true, true])
    end
  end

  it "refuses ends it cannot use with a SetupError, naming the variable and never what it holds" do
    fresh_python(attach: "nonsense") do
      expect { DSPyRb::Runtime::Registry.current }
        .to raise_error(DSPyRb::SetupError, /\ADSPY_RB_ATTACH is not two file descriptors, as a host's /)
    end

    fresh_python(attach: "1000,1001") do
      expect { DSPyRb::Runtime::Registry.current }
        .to raise_error(DSPyRb::SetupError, /\ADSPY_RB_ATTACH names ends this process does not hold \(Errno::EBADF\)/)
    end
  end
end

RSpec.describe DSPyRb::Runtime::Attachment, "claimed as the gem loads" do
  # Run in a process started before the first call: whether it holds the variable, and how many of the ends.
  let(:grandchild) do
    <<~RUBY
      ends = ARGV[0].split(",").map { Integer(_1) }
      held = ends.count { IO.for_fd(_1, autoclose: false).fileno rescue false }
      puts [ENV.key?("DSPY_RB_ATTACH"), held].inspect
    RUBY
  end

  it "keeps the host's variable and ends from any process started here before the first call" do
    reader, writer = IO.pipe
    ends = "#{reader.fileno},#{writer.fileno}"
    loader = "require 'dspy_rb'; system(RbConfig.ruby, '-e', ARGV[0], ARGV[1])"
    command = [RbConfig.ruby, "-I", File.join(Support::ROOT, "lib"), "-e", loader, grandchild, ends]

    passed = { reader.fileno => reader.fileno, writer.fileno => writer.fileno }
    output, = Open3.capture2({ "DSPY_RB_ATTACH" => ends }, *command, **passed)

    expect(output.chomp).to eq("[false, 0]")
  end
end
