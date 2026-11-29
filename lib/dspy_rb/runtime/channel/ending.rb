# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # What a request's caller raises for any end but the reply asked for, with what the request spent.
      module Ending
        class << self
          # `kept`, the first fatal exception one of its callbacks raised, outranks `ended`, its reply or loss.
          def error(kept, ended, spend, request)
            case kept
            when nil then of(ended, spend, request)
            when Values::Fault then Malformed.new(kept.reason, spend, request)
            # A stop met within one of its callbacks ends it too, with what it spent itself.
            when Stopped then Stopped.new(kept.stop, spend, request)
            else kept
            end
          end

          private

          def of(ended, spend, request)
            case ended
            when Values::Loss then Unavailable.new(ended.reason, spend, request)
            when Values::Fault then Malformed.new(ended.reason, spend, request)
            when Wire::Failed then DSPyError.for(ended.error, spend, request)
            when Wire::Stopped then Stopped.new(ended.stop, spend, request)
            when Wire::Cancelled then Cancelled.new(spend, request)
            when Wire::Refused then Refused.new(ended.reason, spend, request)
            else Malformed.new("an unexpected #{ended.kind} reply", spend, request)
            end
          end
        end
      end
    end
  end
end
