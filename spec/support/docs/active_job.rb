# frozen_string_literal: true

module Docs
  # Active Job 8.1, as much as a page's job uses, for a repo that holds no Rails gem: its runs are in process.
  module ActiveJob
    # A job's base class: `around_perform` callbacks run around `perform`, outermost first, as Active Job runs them.
    class Base
      # As active_job/core.rb:19 keeps them.
      attr_accessor :arguments

      class << self
        # Its block takes the job and the rest of the chain, run with the job as self (active_support/callbacks.rb:453).
        def around_perform(&callback)
          own_callbacks << callback
        end

        # A job of `arguments`, performed at once, giving what `perform` gives (active_job/execution.rb:22-24, 38-44).
        def perform_now(*arguments)
          new.tap { _1.arguments = arguments }.perform_now
        end

        # An error of these classes ends the job, which gives the error (exceptions.rb:109-117, rescuable.rb:93-95).
        def discard_on(*errors)
          own_discards.concat(errors)
        end

        def discards
          inherited = superclass.respond_to?(:discards) ? superclass.discards : []

          inherited + own_discards
        end

        # A base class's callbacks before a subclass's, so they run outermost.
        def callbacks
          inherited = superclass.respond_to?(:callbacks) ? superclass.callbacks : []

          inherited + own_callbacks
        end

        private

        def own_callbacks
          @own_callbacks ||= []
        end

        def own_discards
          @own_discards ||= []
        end
      end

      def perform_now
        performed = nil
        innermost = -> { performed = perform(*arguments) }

        chain = self.class.callbacks.reverse.reduce(innermost) do |inner, callback|
          -> { instance_exec(self, inner, &callback) }
        end

        chain.call

        performed
      rescue *self.class.discards => e
        e
      end
    end
  end
end
