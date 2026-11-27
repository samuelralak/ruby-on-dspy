# frozen_string_literal: true

module DSPyRb
  module Runtime
    # A host's two ends, as DSPY_RB_ATTACH names them, and the process the host gave them to.
    class Attachment < Dry::Struct
      schema schema.strict

      attribute :ends, Wire::Types::Strict::String

      # A forked child holds copies of its parent's ends, which only the parent may use.
      attribute(:pid, Wire::Types::Strict::Integer.default { ::Process.pid })

      def self.of(ends) = ends.is_a?(Attachment) ? ends : new(ends:)

      # The reply end Ruby reads, then the request end it writes, made close-on-exec.
      def open
        raise SetupError, "attach mode does not survive fork; spawn instead" unless pid == ::Process.pid

        reads, writes = numbers
        opened = [IO.for_fd(reads, "r:UTF-8", autoclose: true), IO.for_fd(writes, "w:UTF-8", autoclose: true)]

        # The host passed them across exec; a process started here must not hold them too.
        opened.each { _1.close_on_exec = true }
      rescue SystemCallError => e
        raise SetupError,
              "#{Wire::ATTACH} names #{ends}, ends this process does not hold (#{e.class}): start it with the " \
              "host's Channel.child_args()"
      end

      private

      def numbers
        found = ends.split(",").map { Integer(_1, exception: false) }

        return found if found.size == 2 && found.all? { _1&.>=(0) }

        raise SetupError,
              "#{Wire::ATTACH} is #{ends.inspect}: it names two file descriptors, as a host's Channel.child_args() " \
              "sets it"
      end
    end
  end
end
