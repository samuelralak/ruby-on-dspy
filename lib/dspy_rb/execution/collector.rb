# frozen_string_literal: true

module DSPyRb
  module Execution
    # One program call's predictor names, its predictors' spend, and its stop.
    class Collector
      extend Dry::Initializer

      param :names, Wire::Types::Strict::Hash
      param :parent, Wire::Types.Instance(Collector).optional, default: proc {}, reader: :private
      option :spent, default: proc { Values::Spend.new }, reader: :private
      option :lock, default: proc { Mutex.new }, reader: :private
      option :fiber, default: proc { Fiber.current }, reader: :protected
      option :stops, default: proc { [] }, reader: :private

      def name(predictor)
        names.fetch(predictor) do
          raise Error,
                "a #{predictor.class} called in a program's forward is not one of its predictors: hold it in " \
                "an instance variable of the program"
        end
      end

      # A predictor call's spend, summed into this program's and into every program it runs within.
      def add(spend)
        lock.synchronize { @spent += spend }

        parent&.add(spend)
      end

      def spend
        lock.synchronize { spent }
      end

      def stopped
        root.first_stop
      end

      # Thrown on the outermost call's fiber, where no rescue can take it; raised on any other.
      def stop(error)
        root.keep(error)
        throw(root, error) if Fiber.current.equal?(root.fiber)

        raise error
      end

      def stop_if_stopped
        stop(stopped) if stopped
      end

      # Kept as its stop, as a listener's raise is, which unwinds on its own: every later request is refused, and the
      # outermost call raises it though its forward rescued it.
      def hold(error)
        root.keep(error)
      end

      protected

      def root
        parent ? parent.root : self
      end

      def keep(error)
        lock.synchronize { stops << error }
      end

      def first_stop
        lock.synchronize { stops.first }
      end
    end
  end
end
