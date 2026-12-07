# frozen_string_literal: true

# DSPy's streaming, which gives a predictor's outputs as the model writes them.
module DSPyRb
  LISTENERS = Wire::Types::Strict::Array.of(Wire::Types.Instance(Wire::StreamListener)).constrained(min_size: 1)
  private_constant :LISTENERS

  # DSPy's streamify, as a lambda: its block takes each value on the caller's thread, and it returns the Prediction.
  def self.streamify(program, stream_listeners:)
    unless program.is_a?(Predict)
      raise Error, "streamify takes a Predict, ChainOfThought or ReAct, not #{Error.class_of(program)}"
    end

    listeners = Wire::Departure.taken(LISTENERS, stream_listeners, "streamify's stream_listeners")

    lambda do |**inputs, &block|
      raise Error, "a streamified call takes a block, given each value DSPy streams" unless block
      raise Error, "a call can't stream inside a tool or other code DSPy calls" if Execution::Context.current.callback

      # A ReAct's tools answer its callbacks, as in its own call.
      serve = Execution::Toolbox.new(program.tools) if program.is_a?(ReAct)

      Execution::Step.new(program).call(program.predictor, inputs, serve:, listeners:, &block)
    end
  end
end
