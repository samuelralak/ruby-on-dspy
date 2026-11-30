# frozen_string_literal: true

module Support
  # A stand-in host whose load gives a dataset's splits: two Examples, none, and one DSPy could not read.
  module LoadingHost
    TRAIN = [{ record: { color: "teal", dspy_split: "train" }, input_keys: ["color"] }, { record: {} }].freeze
    FAILURE = { ancestry: %w[AttributeError Exception], message: "no _test", retryable: false }.freeze

    def loading_host
      @loading_host ||= Host.new(->(request) { loaded(request) })
    end

    # The sources of the loads it was asked for.
    def sources
      loading_host.requests.size.times.map { loading_host.requests.pop }.filter_map { _1[:source] }
    end

    def loaded(request)
      return Support.answer(request) unless request[:kind] == "load"

      splits = [{ name: "train", examples: TRAIN }, { name: "dev", examples: [] }, { name: "test", error: FAILURE }]

      { id: request[:id], kind: "loaded", splits: }
    end
  end
end
