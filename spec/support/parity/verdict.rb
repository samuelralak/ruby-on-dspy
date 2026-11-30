# frozen_string_literal: true

module Parity
  # What one run's results say against another's: where a control departs from its case, and which model calls
  # misreport the text their predictor holds.
  module Verdict
    class << self
      # A control's first departure from its case: what it raised, its requests' count, bodies or headers, its outcomes.
      def difference(kase, control)
        raised = errors(control) - errors(kase)

        return "raised #{raised.join(", ")}" if raised.any?

        departure(kase[:requests], control[:requests]) ||
          (kase[:outcomes] == control[:outcomes] ? "nothing" : "gave other outcomes")
      end

      # Each model call's instruction must be the raw text its predictor holds; a judge's calls hold their own, and a
      # direct call none.
      def misreported(kase, result)
        result[:outcomes].zip(result[:calls]).flat_map do |outcome, calls|
          calls.reject { reported?(kase, outcome["instructions"], _1) }
        end
      end

      private

      def reported?(kase, held, call)
        return call.instruction.nil? if kase.direct && call.component.nil?

        kase.judges.include?(call.component) || call.instruction == held.fetch(call.component || held.keys.first)
      end

      def errors(result)
        result[:outcomes].filter_map { _1["error"] }
      end

      def departure(sent, other)
        return "made #{other.size} requests, not #{sent.size}" if sent.size != other.size
        return "sent other bodies" if sent.map { _1["body"] } != other.map { _1["body"] }

        "sent other headers" if sent.map { _1["headers"] } != other.map { _1["headers"] }
      end
    end
  end
end
