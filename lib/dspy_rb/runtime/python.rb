# frozen_string_literal: true

module DSPyRb
  module Runtime
    # A running Python.
    class Python
      extend Dry::Initializer

      param :channel, Wire::Types.Instance(Channel), reader: :private
      param :welcome, Wire::Types.Instance(Wire::Welcome)

      # None for a Python whose process the gem did not start, which it never replaces.
      option :child, Wire::Types.Instance(Child).optional, default: proc {}

      # Python exits at the end of its input; signals follow only if it does not.
      def self.finish(channel, child)
        channel.close
        child&.stop
      end

      def pid
        child&.pid
      end

      # A streamed request's values go to `stream`: one is Ruby's own, never made within a callback.
      def ask(shape, stream: nil, **)
        channel.ask(shape, **, &stream)
      end

      def replaceable?
        !child.nil? && channel.lost?
      end

      def stop(grace)
        channel.drain(grace)
        self.class.finish(channel, child)
      end

      def forget
        channel.forget
      end
    end
  end
end
