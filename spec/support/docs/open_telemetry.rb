# frozen_string_literal: true

module Docs
  # OpenTelemetry's API 1.11, as much as a page's tracing uses, each finished span kept as the SDK's tests keep them.
  module OpenTelemetry
    @lock = Mutex.new
    @finished = []
    @errors = []

    class << self
      def tracer_provider
        TracerProvider.new
      end

      # As opentelemetry.rb:44 takes them; the SDK's own handler logs them.
      def handle_error(exception: nil, message: nil)
        @lock.synchronize { @errors << [message, exception] }
      end

      def finished(span)
        @lock.synchronize { @finished << span }
      end

      def finished_spans
        @lock.synchronize { @finished.dup }
      end

      def errors
        @lock.synchronize { @errors.dup }
      end

      def reset
        @lock.synchronize do
          @finished.clear
          @errors.clear
        end
      end
    end

    # The span in force on this fiber, kept per fiber as opentelemetry/context.rb:11 keeps it, so a new thread has none.
    class Context
      extend Dry::Initializer

      KEY = :docs_opentelemetry_context

      param :span, optional: true

      def self.current
        Thread.current[KEY] || new
      end

      def self.with(span)
        outer = Thread.current[KEY]

        Thread.current[KEY] = new(span)
        yield Thread.current[KEY]
      ensure
        Thread.current[KEY] = outer
      end
    end

    # A span's status, as opentelemetry/trace/status.rb:38-40 makes an error's.
    module Trace
      # Only the error status: a span with none set stays unset.
      class Status
        extend Dry::Initializer

        param :code
        param :description

        def self.error(description = "")
          new(:error, description)
        end
      end
    end

    # As opentelemetry/trace/tracer_provider.rb:26 gives a tracer by its name.
    class TracerProvider
      def tracer(name)
        Tracer.new(name)
      end
    end

    # Starts spans under a parent, as opentelemetry/trace/tracer.rb:34-44 and 58 do, the SDK's kind when none is given.
    class Tracer
      extend Dry::Initializer

      param :name

      def in_span(name)
        span = start_span(name)

        Context.with(span) { |context| yield span, context }
      ensure
        span&.finish
      end

      def start_span(name, with_parent: nil, attributes: nil, start_timestamp: nil, kind: nil)
        parent = (with_parent || Context.current).span

        Span.new(
          name,
          parent:,
          attributes: attributes || {},
          start_timestamp: start_timestamp || Time.now,
          kind: kind || :internal
        )
      end
    end

    # A span as the SDK's span takes its status and end (opentelemetry/sdk/trace/span.rb:217, 267).
    class Span
      extend Dry::Initializer

      param :name
      option :parent
      option :attributes
      option :start_timestamp
      option :kind
      option :status, optional: true
      option :end_timestamp, optional: true

      attr_writer :status

      def finish(end_timestamp: nil)
        @end_timestamp = end_timestamp || Time.now

        OpenTelemetry.finished(self)
      end
    end
  end
end
