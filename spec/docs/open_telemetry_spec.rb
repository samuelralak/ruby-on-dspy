# frozen_string_literal: true

require_relative "../support/docs/open_telemetry"

RSpec.shared_context "with a tracer whose spans are kept" do
  let(:tracer) { Docs::OpenTelemetry.tracer_provider.tracer("docs") }

  before { Docs::OpenTelemetry.reset }
end

RSpec.describe Docs::OpenTelemetry, "as it starts spans" do
  include_context "with a tracer whose spans are kept"

  it "keeps each finished span, a span started inside in_span under in_span's own" do
    tracer.in_span("job") { tracer.start_span("call", kind: :client).finish }

    call, job = described_class.finished_spans

    expect([call.name, call.parent, call.kind, job.parent, job.kind]).to eq(["call", job, :client, nil, :internal])
  end

  it "starts a span under the parent it is given, though another is current" do
    parent = tracer.in_span("job") { |_span, context| context }

    tracer.in_span("other") { tracer.start_span("call", with_parent: parent).finish }

    call = described_class.finished_spans.find { _1.name == "call" }

    expect(call.parent.name).to eq("job")
  end

  it "keeps the current span per thread, so a new thread starts with none" do
    seen = tracer.in_span("job") { Thread.new { described_class::Context.current.span }.value }

    expect(seen).to be_nil
  end
end

RSpec.describe Docs::OpenTelemetry, "as spans end" do
  include_context "with a tracer whose spans are kept"

  it "keeps the times and status a span is given" do
    started = Time.at(0)
    span = tracer.start_span("call", start_timestamp: started)

    span.status = described_class::Trace::Status.error("failed")
    span.finish(end_timestamp: started + 1)

    expect([span.start_timestamp, span.end_timestamp, span.status.code, span.status.description])
      .to eq([started, started + 1, :error, "failed"])
  end

  it "keeps each error it is handed" do
    error = ArgumentError.new("planted")

    described_class.handle_error(exception: error, message: "a span")

    expect(described_class.errors).to eq([["a span", error]])
  end
end
