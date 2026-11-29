# frozen_string_literal: true

module Conformance
  # The stand-in provider that every LM made takes while a run is on it, a translation's own among them, as
  # python/tests/support/conformance/reference.py makes every dspy.LM: its address, and DSPy's cache and retries off.
  module StandIn
    # The path under the address each provider's requests take, by its prefix: OpenAI's under /v1, as the parity
    # harness addresses it, any other's at the address itself.
    PATHS = { "openai" => "/v1" }.freeze

    # DSPyRb::LM's builder, given the stand-in's options while a run is on it.
    module Built
      def [](model, **options)
        StandIn.address ? super(model, **options.merge(StandIn.options(model))) : super
      end
    end

    class << self
      attr_reader :address

      def on(address)
        @address = address
      end

      def off
        @address = nil
      end

      def options(model)
        { api_base: "#{address}#{PATHS.fetch(model.split("/").first, "")}", cache: false, num_retries: 0 }
      end

      # What the reference makes every dspy.LM take, as its one argument.
      def description
        { address:, paths: PATHS }
      end
    end
  end

  DSPyRb::LM.singleton_class.prepend(StandIn::Built)
end
