# frozen_string_literal: true

module DSPyRb
  # DSPy's ReAct over Ruby tools, ending by submit: DSPyRb::ReAct[signature, tools: [Search.new], max_iters: 4].
  class ReAct < Predict
    # Its own frozen copy of the tools, as Python holds those it was described with; none is refused naming the builder.
    option :tools, proc { |given, react| taken_tools(given, react.class) }, default: proc { needs_tools }

    # The signature's instructions go into ReAct's own text as its task; no max_iters leaves DSPy's 20.
    def self.[](signature, tools:, max_iters: nil, lm: nil)
      signature = taken_signature(signature)
      described = {
        kind: "react",
        fields: signature.fields,
        tools: usable(tools).map { _1.class.description },
        max_iters:,
        task: signature.instructions
      }

      new(Wire::Departure.taken(Wire::Predictor, described.compact, name), tools:, signature:).with_lm(lm)
    end

    # Refused by place and class alone.
    def self.usable(tools)
      raise Error, "a ReAct's tools come as an Array, not #{Error.class_of(tools)}" unless tools.is_a?(::Array)

      stray = tools.index { !_1.is_a?(Tool) }

      return tools unless stray

      raise Error, "a ReAct's tools are DSPyRb::Tool instances: item #{stray} is #{Error.class_of(tools[stray])}"
    end

    # The signature given, refused naming the builder for an input DSPy's ReAct takes as its own option.
    def self.taken_signature(given)
      signature = Signature.for(given, name)
      inputs = signature.fields.filter_map { [_1.name, nil] if _1.role == "input" }.to_h

      Execution::Inputs.refuse_reserved(inputs, name, "react")
      signature
    end

    # Tools given to `new` of `made`, any but an Array refused by the place alone.
    def self.taken_tools(given, made)
      Values::Types.frozen(Wire::Departure.taken(Wire::Types::Strict::Array, given, "#{made.name}.new"))
    end

    private_class_method :usable, :taken_signature, :taken_tools

    def call(**inputs)
      Parts.new(self).refuse_changed("#{self.class}#call")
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

    def rebuilt(predictor, lm: self.lm)
      self.class.new(predictor, tools:, signature:, lm:)
    end

    # As `new` is refused without tools, advising its builder.
    def needs_tools
      raise Error, "#{self.class.name}.new needs tools: make one with #{self.class.name}[signature, tools:]"
    end
  end
end
