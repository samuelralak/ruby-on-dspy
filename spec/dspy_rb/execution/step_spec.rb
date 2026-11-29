# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Step, "given a reply" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_stopping_host(example) }

  it "gives the reply asked for with what it spent, and adds that to the program's spend" do
    prediction = program do
      def forward(question:)
        @answer.call(question:)
      end
    end.call(question: "?")

    expect([prediction.answer, prediction.spend.calls.map(&:component)]).to eq(["ok", ["answer"]])
  end

  it "raises another reply's error, with what it spent, and adds that to the program's spend" do
    rescuing = program do
      def forward(question:)
        @answer.call(question: "fail")
      rescue DSPyRb::DSPyError => e
        log << e.spend.calls.size
        @answer.call(question:)
      end
    end

    expect([rescuing.call(question: "?").spend.calls.size, rescuing.log]).to eq([2, [1]])
  end
end

RSpec.describe DSPyRb::Execution::Step, "given a reply it cannot read" do
  include Support::Programs

  # A host whose call asking "broken" makes one model call, then answers with a reply that breaks the wire.
  let(:host) do
    Support::Host.new do |request|
      next Support::PlayedHosts.reply(request) unless request.dig(:inputs, :question) == "broken"

      id = request[:id]

      [{ id:, kind: "progress", call: Support.model_call(request) }, { id:, kind: "completed", outputs: 1 }]
    end
  end

  around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

  it "raises Malformed with the calls that arrived, and adds them to the program's spend" do
    rescuing = program do
      def forward(question:)
        @answer.call(question: "broken")
      rescue DSPyRb::Malformed => e
        log << e.spend.calls.size
        @answer.call(question:)
      end
    end

    expect([rescuing.call(question: "?").spend.calls.size, rescuing.log]).to eq([2, [1]])
  end
end
