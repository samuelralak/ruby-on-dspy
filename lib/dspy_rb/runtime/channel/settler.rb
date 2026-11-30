# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # Sees each request through once its caller stops waiting, on a thread of its own while Python writes for it.
      class Settler
        extend Dry::Initializer

        # The longest a late call is followed past its reply: one in a hung engine never ends.
        FOLLOW = 3_600

        param :traffic, Wire::Types.Instance(Traffic), reader: :private
        option :channel, Wire::Types.Instance(Channel), reader: :private

        # Its reply frees its slot; a request left without one is cancelled, its slot held until the reply.
        def settle(exchange)
          Thread.handle_interrupt(Object => :never) { settled(exchange) }
        end

        private

        def settled(exchange)
          if exchange.answered?
            traffic.release(exchange)
            ended(exchange)
          elsif exchange.written? && !channel.lost?
            cancel(exchange)
          else
            traffic.drop(exchange)
          end
        end

        # Late calls, or calls let go yet to arrive, are reported on a thread of its own, out of the caller's reach.
        def ended(exchange)
          return follow(exchange) if exchange.late? || exchange.reporter.keeping?

          traffic.drop(exchange)
          exchange.reporter.close(exchange.reply)
        end

        # Written under settle's mask, so a second interrupt cannot drop it and leave Python spending for the request.
        def cancel(exchange)
          exchange.cancel!
          follow(exchange)
          channel.notify(Wire::Cancel.new(of: exchange.id))
        end

        def follow(exchange)
          Thread.new(exchange) { followed(_1) }
        rescue ThreadError
          channel.lose("Ruby could not start a thread to follow a request (ThreadError)")
          traffic.drop(exchange)
        end

        # Its reply and late model calls, taken on a thread of their own: a silent window still loses the channel.
        def followed(exchange)
          Thread.current.report_on_exception = false
          exchange.wait { channel.lose(channel.silent(exchange)) } unless exchange.answered?
          traffic.release(exchange)
          exchange.trail(FOLLOW)
          exchange.reporter.close(exchange.reply)
        ensure
          traffic.drop(exchange)
        end
      end
    end
  end
end
