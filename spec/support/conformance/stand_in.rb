# frozen_string_literal: true

module Conformance
  # The stand-in every LM takes in a run on it, as the Python reference makes every dspy.LM: cache and retries off.
  module StandIn
    # Each provider's path under the address, by prefix: OpenAI's under /v1, as parity has it, any other's at the root.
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
