# frozen_string_literal: true

RSpec.describe DSPyRb::Module, "met by a host's stop" do
  include Support::Programs

  around { |example| on_stopping_host(example) }

  it "is not swallowed by a rescue, and carries the host's class, attributes and calls" do
    stopped = program do
      def forward(question:)
        @answer.call(question:)
      rescue StandardError => e
        log << e
        DSPyRb::Prediction[answer: "swallowed"]
      end
    end

    expect { stopped.call(question: "stop") }.to raise_error(DSPyRb::Stopped) do |error|
      expect([error.python_class, error.attributes, error.spend.calls.map(&:component)])
        .to eq(["pilot.Cap", { code: 75 }, ["answer"]])
    end

    expect(stopped.log).to eq([])
  end
end

RSpec.describe DSPyRb::Module, "unwound by a host's stop" do
  include Support::Programs

  around { |example| on_stopping_host(example) }

  it "runs every ensure on its way out" do
    stopped = program do
      def forward(question:)
        @answer.call(question:)
      rescue StandardError
        log << :rescued
      ensure
        log << :ensured
      end
    end

    expect { stopped.call(question: "stop") }.to raise_error(DSPyRb::Stopped)
    expect(stopped.log).to eq([:ensured])
  end
end

RSpec.describe DSPyRb::Module, "nested, under a host's stop" do
  include Support::Programs

  around { |example| on_stopping_host(example) }

  it "unwinds nested programs to the outermost call, which raises it once" do
    inner = program do
      def forward(question:)
        @answer.call(question:)
      rescue StandardError
        log << :inner_rescued
        raise
      end
    end

    outer = program do
      def forward(question:)
        @inner.call(question:)
      rescue StandardError
        log << :outer_rescued
      end
    end

    outer.instance_variable_set(:@inner, inner)

    expect { outer.call(question: "stop") }.to raise_error(DSPyRb::Stopped)
    expect(inner.log + outer.log).to eq([])
  end
end

RSpec.describe DSPyRb::Module, "stopped on another thread" do
  include Support::Programs

  around { |example| on_stopping_host(example) }

  it "keeps the stop, and no later call reaches the host" do
    stopped = program do
      def forward(question:)
        Thread.new do
          @answer.call(question:)
        rescue DSPyRb::Stopped
          log << :thread_rescued
        end.join(Support::WAIT)

        @answer.call(question: "after")
      end
    end

    expect { stopped.call(question: "stop") }.to raise_error(DSPyRb::Stopped)
    expect([stopped.log, calls_to_host]).to eq([[:thread_rescued], 1])
  end
end

RSpec.describe DSPyRb::Module, "beside other failures" do
  include Support::Programs

  around { |example| on_stopping_host(example) }

  it "leaves a stop met by a predictor called on its own to raise directly" do
    expect { DSPyRb::Predict["question -> answer"].call(question: "stop") }.to raise_error(DSPyRb::Stopped)
  end

  it "leaves other failures to raise and be rescued as ever" do
    rescued = program do
      def forward(question:)
        @answer.call(question:)
      rescue DSPyRb::LMRateLimitError => e
        log << e.class
        DSPyRb::Prediction[answer: "retried later"]
      end
    end

    expect([rescued.call(question: "fail").answer, rescued.log]).to eq(["retried later", [DSPyRb::LMRateLimitError]])
    expect { DSPyRb::Predict["question -> answer"].call(question: "fail") }.to raise_error(DSPyRb::LMRateLimitError)
  end
end

RSpec.describe DSPyRb::Module, "keeping the spend of a call that failed" do
  include Support::Programs

  around { |example| on_stopping_host(example) }

  it "gives a failed call's model calls to on_call and to the program's calls" do
    rescued = program do
      def forward(question:)
        @answer.call(question:)
      rescue DSPyRb::LMRateLimitError
        DSPyRb::Prediction[answer: "later"]
      end
    end

    calls = nil
    seen = seen_by_on_call { calls = rescued.call(question: "fail").spend.calls }

    expect([seen.size, calls.size]).to eq([1, 1])
  end
end

RSpec.describe DSPyRb::Module, "keeping the spend of a call that stopped" do
  include Support::Programs

  around { |example| on_stopping_host(example) }

  it "gives a stopped call's model calls to on_call, and to the stop" do
    stopped = program do
      def forward(question:)
        @answer.call(question:)
      end
    end

    raised = nil

    seen = seen_by_on_call do
      stopped.call(question: "stop")
    rescue DSPyRb::Stopped => e
      raised = e
    end

    expect([seen.size, raised.spend.calls.size]).to eq([1, 1])
  end
end
