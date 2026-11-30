# frozen_string_literal: true

module DSPyRb
  module Execution
    # A context's around hooks, each running the code the gem runs for the caller on a thread of its own.
    module Around
      class << self
        # What the block gives, run inside every hook, the outermost first.
        def run(hooks, &block)
          hooks.reverse.reduce(block) { |inner, hook| -> { hooked(hook, &inner) } }.call
        end

        private

        # A hook that never runs the block fails the code it wraps, rather than skipping it unseen.
        def hooked(hook)
          ran = false
          value = nil

          hook.call do
            ran = true
            value = yield
          end

          raise Error, "an around hook did not run its block" unless ran

          value
        end
      end
    end
  end
end
