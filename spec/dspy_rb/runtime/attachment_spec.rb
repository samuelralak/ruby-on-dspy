# frozen_string_literal: true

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

  it "refuses ends it cannot use with a SetupError, naming the variable" do
    fresh_python(attach: "nonsense") do
      expect { DSPyRb::Runtime::Registry.current }.to raise_error(DSPyRb::SetupError, /DSPY_RB_ATTACH is "nonsense"/)
    end

    fresh_python(attach: "1000,1001") do
      expect { DSPyRb::Runtime::Registry.current }.to raise_error(DSPyRb::SetupError, /ends this process does not hold/)
    end
  end
end
