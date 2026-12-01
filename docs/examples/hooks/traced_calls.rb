# frozen_string_literal: true

# part: listener

# Records each model call as a span, under the span current when the listener was made.
class TracedCalls
  def initialize(tracer)
    @tracer = tracer
    @parent = OpenTelemetry::Context.current
  end

  def call(model_call)
    return if model_call.outcome == "unsent"

    span = span_for(model_call)

    span.status = OpenTelemetry::Trace::Status.error(model_call.error.message) if model_call.outcome == "failed"
  rescue StandardError => e
    OpenTelemetry.handle_error(exception: e, message: "a model call's span")
  ensure
    span&.finish
  end

  private

  def span_for(model_call)
    @tracer.start_span(
      "model call",
      with_parent: @parent,
      kind: :client,
      start_timestamp: started_at(model_call),
      attributes: { "dspy_rb.model" => model_call.model }
    )
  end

  def started_at(model_call)
    Time.now - (model_call.duration_ms / 1000.0)
  end
end

# part: use

tracer = OpenTelemetry.tracer_provider.tracer("helpdesk")

tracer.in_span("summarize ticket") do
  DSPyRb.context(on_call: TracedCalls.new(tracer)) do
    DSPyRb::Predict["ticket -> summary"].call(ticket: "Hi, I was charged twice for order 4521.")
  end
end
