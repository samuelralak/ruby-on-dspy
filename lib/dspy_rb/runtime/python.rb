# frozen_string_literal: true

module DSPyRb
  module Runtime
    # A running Python, spawned or a host's.
    class Python
      extend Dry::Initializer

      param :channel, Wire::Types.Instance(Channel), reader: :private
      param :welcome, Wire::Types.Instance(Wire::Welcome)

      # None when attached: the host owns its process.
      option :child, Wire::Types.Instance(Child).optional, default: proc {}
      option :deadline, default: proc { Deadline.new(welcome) }, reader: :private

      # Python exits at the end of its input; signals follow only if it does not.
      def self.finish(channel, child)
        channel.close
        child&.stop
      end

      def pid = child&.pid

      def ask(shape, **fields) = channel.ask(shape, deadline: deadline.for(shape, fields), **fields)

      def replaceable? = !child.nil? && channel.lost?

      def stop(grace)
        channel.drain(grace)
        self.class.finish(channel, child)
      end

      def forget = channel.forget
    end
  end
end
