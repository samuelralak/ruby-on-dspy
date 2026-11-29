# frozen_string_literal: true

module Conformance
  # What every page's translation shares: what it shows its reader, and the files conformance:fetch downloaded.
  module Translation
    class << self
      # Each block's method in page order, a block that raises shown by its error's class, as a notebook shows a
      # cell's and runs the next: the translation, and each block's error, by the block's id.
      def run(kase)
        translation = kase.translation.new
        raised = Docs.chain(kase).filter_map { |block| translation.ran(block)&.then { [block, _1] } }

        [translation, raised]
      end

      # Its outcomes as JSON, each by its method's value; `describe` gives a program as DSPy builds it.
      def outcomes(kase, translation, describe)
        outcomes = kase.outcomes.to_h { [_1, Seen.of(translation.public_send(_1), describe)] }

        JSON.parse(JSON.generate(outcomes))
      end

      # An error as both sides give it: its class, Python's own for one raised in Python, with Python's message.
      def raised(block, error)
        python = error.is_a?(DSPyRb::DSPyError)
        named = { "block" => block, "class" => python ? error.python_class : error.class.name }

        python ? named.merge("message" => error.failure.message) : named
      end
    end

    # Runs one block, giving back what it raised, which it shows by its class.
    def ran(block)
      public_send(Docs.method_for(block))
      nil
    rescue StandardError => e
      show({ "raised" => Translation.raised(block, e)["class"] })
      e
    end

    # As Python's print or a displayed value shows them.
    def show(*values)
      shown.concat(values)
      nil
    end

    def shown
      @shown ||= []
    end

    def fetched(name)
      File.join(Fixtures.files, name)
    end
  end
end
