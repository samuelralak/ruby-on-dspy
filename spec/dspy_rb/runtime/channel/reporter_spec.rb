# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Reporter do
  let(:root) { DSPyRb::Runtime::Channel::Exchange.new(DSPyRb::Wire::Hello.new(id: 1, protocol: 4), window: 5) }

  let(:pending) { DSPyRb::PendingCall.new(id: "c1", model: "m", messages: [], settings: {}, n: 1) }

  it "gives each call that arrives to the report, with the outermost request" do
    seen = []
    call = DSPyRb::Call.new(Support.model_call({}))

    described_class.new(->(*given) { seen << given }, root).arrived(call)

    expect(seen).to eq([[call, root]])
  end

  it "keeps a listener's raise at a call never sent from going further" do
    reporter = described_class.new(->(*) { raise IOError, "tracer down" }, root)

    expect { reporter.unsent(pending) }.not_to raise_error
  end
end
