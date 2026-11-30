# frozen_string_literal: true

module Conformance
  # The stand-in provider every LM takes in a run on it, as python/tests/support/conformance/reference.py makes every
  # dspy.LM take it: its address, and DSPy's cache and retries off.
  module StandIn
    # The path under the address each provider's requests take, by its prefix: OpenAI's under /v1, as the parity
    # harness addresses it, any other's at the address itself.
    PATHS = { "openai" => "/v1" }.freeze

    class << self
      def options(model)
        { api_base: "#{Support.provider}#{PATHS.fetch(model.split("/").first, "")}", cache: false, num_retries: 0 }
      end

      # What the reference makes every dspy.LM take, as its one argument.
      def description
        { address: Support.provider, paths: PATHS }
      end
    end
  end
end

# Every LM an example makes, a translation's own among them, takes the stand-in's options.
RSpec.shared_context "with every LM on the stand-in" do
  before do
    allow(DSPyRb::LM).to receive(:[]).and_wrap_original do |made, model, **options|
      made.call(model, **options, **Conformance::StandIn.options(model))
    end
  end
end
