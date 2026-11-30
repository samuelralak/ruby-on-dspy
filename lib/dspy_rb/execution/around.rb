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
      option :raised, default: proc {}, reader: :private

      # What the block gives, run inside every hook, the outermost first.
      def self.run(hooks, &block)
        hooks.reverse.reduce(block) { |inner, hook| -> { new(hook).call(&inner) } }.call
      end

      # The block runs exactly once, else the code fails; what the block raised is raised, though the hook rescued it.
      def call(&)
        hook.call { once(&) }

        raise raised if raised
        raise Error, "an around hook did not run its block" if runs.zero?

        value
      end

      private

      def once
        raise Error, "an around hook ran its block twice" if (@runs += 1) > 1

        @value = yield
        returned = true

        value
      ensure
        # Of any kind: a gate's refusal a hook hid would let its call go.
        @raised ||= $ERROR_INFO unless returned
      end
    end
  end
end
