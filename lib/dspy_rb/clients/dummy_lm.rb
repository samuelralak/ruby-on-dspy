# frozen_string_literal: true

module DSPyRb
  # DSPy's own test model (dspy/utils/dummies.py:16), its answers scripted: DSPyRb::DummyLM[[{ category: "bug" }]].
  class DummyLM
    extend Dry::Initializer

    # What Python builds it from: its answers and DSPy's options for it; a refusal names the class being made.
    param :description, proc { |given, lm| described(given, lm.class) }

    # The indexes of a list's answers no call has used, kept here, since Python builds a DummyLM for each request.
    option :unused, default: proc { Thread::Queue.new(indexes) }, reader: :private

    # DSPy's four parameters (dspy/utils/dummies.py:69-75); nil leaves DSPy's default.
    def self.[](answers, follow_examples: nil, reasoning: nil, adapter: nil)
      given = { answers: checked(answers, to_s), follow_examples:, reasoning:, adapter: }

      new(Wire::Departure.taken(Wire::DummyLM, given.compact, to_s))
    end

    # Each answer as JSON carries it, a refusal naming its place; answers of another shape are left for the wire.
    def self.checked(answers, place)
      at = ->(key, answer) { Wire::Json.values(answer, "#{place}'s answers[#{key.inspect}]") }

      case answers
      when ::Array then answers.each_with_index.map { |answer, index| at[index, answer] }
      when ::Hash then texts(answers, place).to_h { |text, answer| [text, at[text, answer]] }
      else answers
      end
    end

    # A Symbol key as its String, refused when that String is a key too; any other as given, for the wire to refuse.
    def self.texts(answers, place)
      twice = answers.keys.grep(::Symbol).map(&:to_s).find { answers.key?(_1) }

      raise Error, "#{place}'s answers[#{twice.inspect}] is given twice, as a Symbol and as a String" if twice

      answers.transform_keys { _1.is_a?(::Symbol) ? _1.to_s : _1 }
    end

    # The description `new` takes; anything else is its builder's.
    def self.described(given, made)
      return given if given.is_a?(Wire::DummyLM)

      raise Error, "#{made}.new takes the description Python builds it from: make one with #{made}[answers]"
    end

    private_class_method :checked, :texts, :described

    # DSPy's lm(prompt, **options), as DSPyRb::LM#call: its list of outputs, each answer as the adapter formats it.
    def call(prompt, **options)
      Execution::Step.new.generate(self, prompt, options, place: "#{self.class}#call")
    end

    # DSPy's lm.copy(**options), as DSPyRb::LM#copy, going on with this one's script: the two share its unused answers.
    def copy(**options)
      options = Wire::Json.values(options, "#{self.class}#copy")

      self.class.new(description.new(copies: [*description.copies, options]), unused:)
    end

    # DSPy's lm.kwargs, as DSPyRb::LM#kwargs.
    def kwargs
      Execution::Step.new.kwargs(self)
    end

    # Each answer's index once, whatever thread or process asks; nil once none is left.
    def next_index
      unused.pop(timeout: 0)
    end

    private

    # Text-keyed answers have none: DSPy finds them in the prompt.
    def indexes
      answers = description.answers

      answers.is_a?(::Array) ? answers.each_index : []
    end
  end
end
