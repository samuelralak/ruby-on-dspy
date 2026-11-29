# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # Reads Python's lines on a thread of its own, never writing: each to its request, each callback to a thread.
      class Listener
        extend Dry::Initializer

        param :reader, Wire::Types.Instance(IO), reader: :private
        option :channel, Wire::Types.Instance(Channel), reader: :private

        def read
          channel.lose(take_lines)
        rescue StandardError => e
          channel.lose("the reply reader failed (#{e.class})")
        ensure
          # Whatever ended the reading, no caller waits for a line it will never deliver.
          channel.lose("the reply reader stopped")
        end

        private

        # A line of Python's as its message, or the Values::Fault a line that breaks the wire reads as.
        def message(line)
          data = JSON.parse(line, symbolize_names: true, allow_duplicate_key: false)
          shape = data.is_a?(::Hash) && Wire::KINDS[data[:kind]]

          shape ? built(shape, data) : Values::Fault.new(reason: "a line of no kind Python writes")
        rescue JSON::ParserError
          # The parser's own message quotes the line.
          Values::Fault.new(reason: "a line that is not JSON with distinct keys")
        end

        def take_lines
          while (line = reader.gets)
            channel.heard
            reason = take(message(line))

            return reason if reason
          end

          "the Python process ended; its stderr says why"
        end

        # Why the reading ends, or nil when the line went where it belongs.
        def take(message)
          case message
          when Wire::Alive then nil
          when Values::Fault then fault(message)
          when *Wire::CALLBACKS then call_back(message.id, request: message.request, message:)
          when Wire::Refused then message.id ? deliver(message) : "Python could not read a request: #{message.reason}"
          else deliver(message)
          end
        end

        def deliver(message)
          channel.deliver(message.id, message)
          nil
        end

        # A broken line goes to the request it names, or ends the reading when it names none.
        def fault(fault)
          if Wire::CALLBACKS.include?(fault.shape) then broken_callback(fault)
          elsif fault.shape == Wire::Progress then missed(fault)
          else broken_reply(fault)
          end
        end

        def broken_reply(fault)
          return fault.reason unless fault.request

          channel.deliver(fault.request, fault)
          nil
        end

        # A model call Ruby could not read goes to its request as one Python could not record, counted until its end,
        # never failing, and ending its follow of a late one.
        def missed(fault)
          return fault.reason unless fault.request

          channel.deliver(fault.request, Wire::Progress.new(id: fault.request))
          nil
        end

        # Answered, fatally, so the Python thread waiting on it returns; its request raises the Fault after its reply.
        def broken_callback(fault)
          return fault.reason unless fault.callback

          channel.exchange(fault.request)&.keep(fault) if fault.request
          call_back(fault.callback, request: fault.request, refusal: fault.reason)
        end

        def built(shape, data)
          shape.new(data)
        rescue Dry::Struct::Error, Error
          callback = Wire::CALLBACKS.include?(shape)
          request = id(data, callback ? :request : :id)
          reason = "#{named(shape, request)} breaks the wire at #{Wire::Departure.at(shape, data)}"

          Values::Fault.new({ reason:, shape:, request:, callback: callback ? id(data, :id) : nil }.compact)
        end

        def named(shape, request)
          return "a #{shape.kind} line" unless request
          return "a callback for request #{request}" if Wire::CALLBACKS.include?(shape)
          return "a model call of request #{request}" if shape == Wire::Progress

          "the reply to request #{request}"
        end

        # A callback's own id is Python's, so it names the Ruby request it serves in `request`.
        def id(data, key)
          Wire::Types::Id.valid?(data[key]) ? data[key] : nil
        end

        def call_back(id, **)
          Callback.new(id, channel:, **).start
          nil
        rescue ThreadError
          "Ruby could not start a thread for a callback (ThreadError)"
        end
      end
    end
  end
end
