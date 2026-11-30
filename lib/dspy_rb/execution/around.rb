# frozen_string_literal: true

require "English"

module DSPyRb
  module Execution
    # One of a context's around hooks, running the code the gem runs for the caller on a thread of its own.
    class Around
      extend Dry::Initializer

      param :hook, Wire::Types.Interface(:call), reader: :private
      option :ran, default: proc { false }, reader: :private
      option :value, default: proc {}, reader: :private
      option :raised, default: proc {}, reader: :private

      # What the block gives, run inside every hook, the outermost first.
      def self.run(hooks, &block)
        hooks.reverse.reduce(block) { |inner, hook| -> { new(hook).call(&inner) } }.call
      end

      # A hook that never runs the block fails the code it wraps; what the code raised is raised, though it rescued.
      def call(&)
        hook.call { once(&) }

        raise raised if raised
        raise Error, "an around hook did not run its block" unless ran

        value
      end

      private

      def once
        @ran = true
        @value = yield
        returned = true

        value
      ensure
        # Of any kind: a gate's refusal a hook hid would let its call go.
        @raised = $ERROR_INFO unless returned
      end
    end
  end
end
