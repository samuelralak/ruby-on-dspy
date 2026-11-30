# frozen_string_literal: true

# part: listener

# Records each model call as a span, under the span that was current when the listener was made.
class TracedCalls
  def initialize(tracer)
    @tracer = tracer
    @parent = OpenTelemetry::Context.current
  end

  def call(call)
    return if call.outcome == "unsent"

    span = span_for(call)

    span.status = OpenTelemetry::Trace::Status.error(call.error.message) if call.outcome == "failed"
    span.finish
  rescue StandardError => e
    OpenTelemetry.handle_error(exception: e, message: "a model call's span")
  end

  private

  def span_for(call)
    @tracer.start_span(
      "model call",
      with_parent: @parent,
      kind: :client,
      start_timestamp: started_at(call),
      attributes: { "dspy_rb.model" => call.model }
    )
  end

  # A listener takes each call as it ends.
  def started_at(call)
    Time.now - (call.duration_ms / 1000.0)
  end
end

# part: use

tracer = OpenTelemetry.tracer_provider.tracer("helpdesk")

tracer.in_span("summarize ticket") do
  DSPyRb.context(on_call: TracedCalls.new(tracer)) do
    DSPyRb::Predict["ticket -> summary"].call(ticket: "Hi, I was charged twice for order 4521.")
  end
end
