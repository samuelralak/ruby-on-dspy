# frozen_string_literal: true

module DSPyRb
  # DSPy's ReAct over Ruby tools, ending by submit: DSPyRb::ReAct[signature, tools: [Search.new], max_iters: 4].
  class ReAct < Predict
    # The Ruby tools DSPy calls back, by their names: its own frozen copy, as Python holds those it was described with;
    # any but an Array refused by the place alone, and none by the builder, where dry-initializer's own is a KeyError.
    option :tools,
           ->(given) { Values::Types.frozen(Wire::Departure.taken(Wire::Types::Strict::Array, given, "#{name}.new")) },
           default: proc { raise Error, "#{self.class.name}.new needs tools: make one with #{self.class.builder}" }

    # The signature's instructions go into ReAct's own text as its task; no max_iters leaves DSPy's 20.
    def self.[](signature, tools:, max_iters: nil)
      signature = Signature.for(signature, name)
      described = {
        kind: "react",
        fields: signature.fields,
        tools: usable(tools).map { _1.class.description },
        max_iters:,
        task: signature.instructions
      }

      new(Wire::Departure.taken(Wire::Predictor, described.compact, name), tools:)
    end

    # Refused by place and class alone.
    def self.usable(tools)
      raise Error, "a ReAct's tools come as an Array, not #{Error.class_of(tools)}" unless tools.is_a?(::Array)

      stray = tools.index { !_1.is_a?(Tool) }

      return tools unless stray

      raise Error, "a ReAct's tools are DSPyRb::Tool instances: item #{stray} is #{Error.class_of(tools[stray])}"
    end

    private_class_method :usable

    def call(**inputs)
      Execution::Step.new(self).call(predictor, inputs, serve: Execution::Toolbox.new(tools))
    end

    # Its turn budget; nil leaves DSPy's 20.
    def max_iters
      predictor.max_iters
    end

    # The signature's instructions, which DSPy writes into ReAct's own text.
    def task
      predictor.task
    end

    # DSPy 3.5 makes a ReAct's model calls through one Predict, held at `react` (dspy/predict/react.py:79).
    def component_name(name)
      "#{name}.react"
    end

    private

    def rebuilt(predictor)
      self.class.new(predictor, tools:)
    end
  end
end
