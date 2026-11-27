# frozen_string_literal: true

module DSPyRb
  # Every error dspy-rb raises.
  class Error < StandardError; end

  # The Python environment is missing or does not match this gem.
  class SetupError < Error; end

  # Python refused a request; nothing ran.
  class Refused < Error; end

  # The Python process was lost, or missed a reply's deadline.
  class Unavailable < Error; end

  # A host's stop, raised by the outermost program call.
  class Stopped < Error
    attr_reader :stop, :calls, :unrecorded

    # Exception takes its message as it is made.
    def initialize(stop, calls, unrecorded = 0)
      @stop = stop
      @calls = calls.freeze
      @unrecorded = unrecorded
      super("stopped by the host: #{stop.python_class}")
    end

    def python_class = stop.python_class

    # Dry::Struct#attributes is the struct's own hash, so the stop's field is read by its key.
    def attributes = stop[:attributes]
  end
end
