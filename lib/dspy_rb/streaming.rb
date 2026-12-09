# frozen_string_literal: true

# DSPy's streaming, which gives a program's outputs as the model writes them.
module DSPyRb
  # DSPy's StreamListener of an output, `predict:` a Module's predictor: StreamListener["answer", predict: rag.draft].
  class StreamListener
    extend Dry::Initializer

    param :description, Wire::Types.Instance(Wire::StreamListener), reader: :private
    option :predict, default: proc {}, reader: :private

    def self.[](signature_field_name, predict: nil, predict_name: nil, allow_reuse: false)
      fields = { signature_field_name: signature_field_name.to_s, predict_name:, allow_reuse: }.compact

      new(Wire::Departure.taken(Wire::StreamListener, fields, name), predict:)
    end

    # As sent for `program`, `predict:` by the path the program holds it at, where Python's copy holds it too.
    def described(program)
      return description unless predict

      path = Parts.new(program).names.fetch(predict) { raise Error, "#{self.class}'s predict: is not the Module's" }

      description.new(predict_path: path)
    end
  end

  LISTENERS = Wire::Types::Strict::Array.of(Wire::Types.Instance(StreamListener)).constrained(min_size: 1)
  private_constant :LISTENERS

  # DSPy's streamify, as a lambda: its block takes each value on the caller's thread, and it returns the Prediction.
  def self.streamify(program, stream_listeners:)
    unless program.is_a?(Predict) || program.is_a?(Module)
      raise Error, "streamify takes a Predict, ChainOfThought, ReAct or Module, not #{Error.class_of(program)}"
    end

    given = Wire::Departure.taken(LISTENERS, stream_listeners, "streamify's stream_listeners")
    listeners = given.map { _1.described(program) }

    lambda do |**inputs, &block|
      raise Error, "a streamified call takes a block, given each value DSPy streams" unless block
      raise Error, "a call can't stream inside a tool or other code DSPy calls" if Execution::Context.current.callback

      streamed(program, inputs, listeners, &block)
    end
  end

  # A Module run whole in Python; a predictor as in its own call.
  def self.streamed(program, inputs, listeners, &)
    Parts.new(program).refuse_changed("a streamified call")

    return Execution::Program.new(Parts.new(program)).streamed(inputs, listeners, &) if program.is_a?(Module)

    # A ReAct's tools answer its callbacks, as in its own call.
    serve = Execution::Toolbox.new(program.tools) if program.is_a?(ReAct)

    Execution::Step.new(program).call(program.predictor, inputs, serve:, listeners:, &)
  end

  private_class_method :streamed
end
