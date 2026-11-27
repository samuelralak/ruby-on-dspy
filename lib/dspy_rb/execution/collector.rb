# frozen_string_literal: true

module DSPyRb
  module Execution
    # One program call's model calls, predictor names and stop.
    class Collector
      extend Dry::Initializer

      param :names, Wire::Types::Strict::Hash
      param :parent, Wire::Types.Instance(Collector).optional, default: proc {}, reader: :private
      option :recorded, default: proc { [] }, reader: :private
      option :lock, default: proc { Mutex.new }, reader: :private
      option :fiber, default: proc { Fiber.current }, reader: :protected
      option :stops, default: proc { [] }, reader: :private
      option :missing, default: proc { 0 }, reader: :private

      def name(predictor)
        names.fetch(predictor) do
          raise Error,
                "a #{predictor.class} called in a program's forward is not one of its predictors: hold it in " \
                "an instance variable of the program"
        end
      end

      def add(call)
        lock.synchronize { recorded << call }

        parent&.add(call)
      end

      def calls = lock.synchronize { recorded.dup }

      def add_unrecorded(count)
        lock.synchronize { @missing += count }

        parent&.add_unrecorded(count)
      end

      def unrecorded = lock.synchronize { missing }

      def stopped = root.first_stop

      # Thrown on the outermost call's fiber, where no rescue can take it; raised on any other.
      def stop(reply)
        root.keep(reply)
        throw(root, reply) if Fiber.current.equal?(root.fiber)

        raise Wire.error_for(reply)
      end

      def stop_if_stopped
        stop(stopped) if stopped
      end

      protected

      def root = parent ? parent.root : self

      def keep(reply) = lock.synchronize { stops << reply }

      def first_stop = lock.synchronize { stops.first }
    end
  end
end
