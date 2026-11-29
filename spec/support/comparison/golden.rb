# frozen_string_literal: true

# What both comparisons share: the parity harness and the conformance suite.
module Comparison
  # Each case's bodies as this DSPy version sends them, which `rake parity:golden` rewrites from Ruby's; DSPy's text in
  # them is under its notice, LICENSE-DSPy.
  module Golden
    FOLDER = File.join(Support::ROOT, "spec", "fixtures", "parity", DSPyRb::DSPY_VERSION)

    class << self
      # The bodies as DSPy sent them, readable: the release note of a DSPy bump is their diff.
      def bodies(requests)
        requests.map { |request| { "path" => request["path"], "body" => JSON.parse(request["body"]) } }
      end

      # The case's golden bodies, written first from `requests` when the run rewrites them; a conformance case's are in
      # a folder of their own.
      def for(kase, requests, folder = FOLDER)
        path = File.join(folder, "#{kase.name.downcase.gsub(/[^a-z0-9]+/, "_").delete_suffix("_")}.json")

        File.write(path, "#{JSON.pretty_generate(bodies(requests))}\n") if ENV["PARITY_GOLDEN"] == "write"

        File.exist?(path) ? JSON.parse(File.read(path)) : "no golden file: run `bundle exec rake parity:golden`"
      end
    end
  end
end
