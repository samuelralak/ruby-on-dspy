# frozen_string_literal: true

require "English"

module DSPyRb
  module Execution
    # One of a context's around hooks, running the code the gem runs for the caller on a thread of its own.
    class Around
      extend Dry::Initializer

      param :hook, Wire::Types.Interface(:call), reader: :private
      option :runs, default: proc { 0 }, reader: :private
      option :value, default: proc {}, reader: :private
      option :returned, default: proc { false }, reader: :private

      class << self
        # What the block gives, run inside every hook, the outermost first; a hook that rescued it gives its own.
        def run(hooks, &block)
          hooks.reverse.reduce(block) { |inner, hook| -> { new(hook).call(&inner) } }.call
        end

        # As run, but what the block raised, of any kind, is raised though a hook rescued it, as a gate's refusal is.
        def guarded(hooks)
          raised = nil

          value = run(hooks) do
            given = yield
            kept = true

            given
          ensure
            raised = $ERROR_INFO unless kept
          end

          raise raised if raised

          value
        end
      end

      # The block runs exactly once, else the code fails.
      def call(&)
        given = hook.call { once(&) }

        raise Error, "an around hook did not run its block" if runs.zero?
        raise Error, "an around hook ran its block twice" if runs > 1

        returned ? value : given
      end

      private

      def once
        raise Error, "an around hook ran its block twice" if (@runs += 1) > 1

        @value = yield
        @returned = true

        value
      end
    end
  end
end
