# frozen_string_literal: true

module DSPyRb
  module Runtime
    # This Ruby process's one Python, started on first use and stopped at exit.
    module Registry
      @lock = Mutex.new

      class << self
        def current
          @lock.synchronize do
            @current = nil if @current&.replaceable?
            @current ||= Startup.start(**DSPyRb.config.to_h.slice(:threads, :env, :logging, :attach))
          end
        end

        def shutdown(grace = DSPyRb.config.grace)
          python = @lock.synchronize { @current.tap { @current = nil } }

          python&.stop(grace)
        end

        # A forked child forgets its parent's Python without writing to it.
        def forget
          @current&.forget
          @current = nil

          # A parent's thread may have held the lock at the fork, and no such thread exists here to release it.
          @lock = Mutex.new
        end
      end

      # Each forked worker starts its own Python.
      module Fork
        def _fork
          pid = super

          Registry.forget if pid.zero?
          pid
        end
      end

      ::Process.singleton_class.prepend(Fork)

      at_exit { Registry.shutdown }
    end
  end
end
