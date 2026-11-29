# frozen_string_literal: true

module Conformance
  # DSPy's docs code at the pinned version, as python/tests/fixtures/conformance/docs/ holds each block's by its id.
  module Docs
    FILE = File.join(Support::ROOT, "python/tests/fixtures/conformance/docs", "#{DSPyRb::DSPY_VERSION}.json")

    class << self
      # The blocks a case runs, in page order: its example's, each it continues, and each a swap stands in for.
      def chain(kase)
        (continued(kase.example) | kase.swaps.map(&:block)).sort_by { _1[/\d+\z/].to_i }
      end

      # The method of a translation that runs the block: block10 for #10, doc3 for a docstring's #doc3.
      def method_for(block)
        place = block.split("#").last

        place.start_with?("doc") ? place.to_sym : :"block#{place}"
      end

      private

      def continued(block)
        [block, *blocks.fetch(block).fetch("continues").flat_map { continued(_1) }].uniq
      end

      def blocks
        @blocks ||= JSON.parse(File.read(FILE)).fetch("blocks")
      end
    end
  end
end
