# frozen_string_literal: true

module DSPyRb
  module Runtime
    # A host's two ends, as DSPY_RB_ATTACH names them, and the process the host gave them to.
    class Attachment
      extend Dry::Initializer

      param :ends, Wire::Types::Strict::String

      # A forked child holds copies of its parent's ends, which only the parent may use.
      option :pid, Wire::Types::Strict::Integer, default: proc { ::Process.pid }, reader: :private

      def self.of(ends)
        return ends if ends.is_a?(Attachment)

        new(Wire::Departure.taken(Wire::Types::Strict::String, ends, "DSPyRb.config.attach"))
      end

      # The ends this process was started with, taken from `env`: no process started here gets the variable or the ends.
      def self.claim(env)
        env.delete(Wire::ATTACH)&.then { new(_1).tap(&:hide) }
      end

      # Ends this process does not hold are left for `open` to refuse.
      def hide
        parsed.compact.each { IO.for_fd(_1, autoclose: false).close_on_exec = true }
      rescue SystemCallError
        nil
      end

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

      def parsed
        ends.split(",").map { Integer(_1, exception: false) }.map { _1&.negative? ? nil : _1 }
      end

      def numbers
        found = parsed

        return found if found.size == 2 && found.all?

        raise SetupError,
              "#{Wire::ATTACH} is #{ends.inspect}: it names two file descriptors, as a host's Channel.child_args() " \
              "sets it"
      end
    end
  end
end
