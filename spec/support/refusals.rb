# frozen_string_literal: true

module Support
  # Arguments the gem refuses, each given a made-up key or an object holding one, and what Ruby prints of an error.
  module Refusals
    # Made up, in a key's shape.
    KEY = "sk-live-0123456789abcdefghij"

    # As a client holds its key: Ruby's inspect shows it.
    HOLDER = Object.new.tap { _1.instance_variable_set(:@token, KEY) }.freeze

    # ENV's stand-in: no Hash, and its inspect prints every variable, as ENV's does.
    ENV_STAND_IN = Object.new.tap do |env|
      variables = { "OPENAI_API_KEY" => KEY }.freeze

      env.define_singleton_method(:to_hash) { variables.dup }

      env.define_singleton_method(:inspect) { variables.inspect }

      env.define_singleton_method(:to_s) { "ENV" }
    end.freeze

    # A key's own text as its to_s, so a refusal that names it by to_s shows the key.
    NAMED = Object.new.tap { |named| named.define_singleton_method(:to_s) { KEY } }.freeze

    # An LM's look-alike, its description a key.
    DESCRIBED = Object.new.tap { |lm| lm.define_singleton_method(:description) { KEY } }.freeze

    ALL = {
      "config.env given ENV" => -> { DSPyRb.config.env = ENV_STAND_IN },
      "config.threads" => -> { DSPyRb.config.threads = HOLDER },
      "a context's LM" => -> { DSPyRb.context(lm: { model: "openai/x", secret: KEY }) { nil } },
      "a context's LM by its description" => -> { DSPyRb.context(lm: DESCRIBED) { nil } },
      "an LM's description to new" => -> { DSPyRb::LM.new(HOLDER) },
      "an LM's option" => -> { DSPyRb::LM["openai/x", extra: HOLDER] },
      "an LM's option of no name" => -> { DSPyRb::LM["openai/x", **{ NAMED => 1 }] },
      "a metric's description to new" => -> { DSPyRb::Metric.new(HOLDER) },
      "an evaluate's option" => -> { DSPyRb::Evaluate[devset: [], num_threads: KEY] },
      "an evaluate's options to new" => -> { DSPyRb::Evaluate.new([], nil, HOLDER) },
      "an evaluate's option of no name" => -> { DSPyRb::Evaluate[devset: [], **{ NAMED => 1 }] },
      "a dataset's option of no name" => -> { DSPyRb::Dataset.colors(**{ NAMED => 1 }) },
      "a dataset's input key" => -> { DSPyRb::Dataset.colors(input_keys: [NAMED]) },
      "a loader's field" => -> { DSPyRb::DataLoader.from_csv("rows.csv", fields: [NAMED]) },
      "an evaluate's program" => -> { DSPyRb::Evaluate[devset: [], metric: ->(*) { 1 }].call(HOLDER) },
      "a signature" => -> { DSPyRb::Predict[HOLDER] },
      "a signature's string form" => -> { DSPyRb::Predict[KEY] },
      "a signature's instructions" => -> { Class.new(DSPyRb::Signature) { instructions HOLDER } },
      "a field's name" => -> { Class.new(DSPyRb::Signature) { input "#{KEY} x" } },
      "a field's type" => -> { Class.new(DSPyRb::Signature) { input :x, HOLDER } },
      "a tool's argument name" => -> { Class.new(DSPyRb::Tool) { arg "#{KEY} x" } },
      "a tool's default" => -> { Class.new(DSPyRb::Tool) { arg :x, default: HOLDER } },
      "a Hub dataset's argument" => -> { DSPyRb::DataLoader.from_huggingface("hub", HOLDER) },
      "a ReAct's tools to new" => -> { DSPyRb::ReAct.new(DSPyRb::ReAct["q -> a", tools: []].predictor, tools: HOLDER) },
      "a PythonRandom's seed" => -> { DSPyRb::PythonRandom.new(HOLDER) },
      "a host's ends" => -> { DSPyRb::Runtime::Attachment.of(KEY).open }
    }.freeze

    module_function

    # Its message, its full message and its inspect, as Ruby prints them, and each cause's, as error trackers report.
    def printed(error)
      causes = []
      cause = error.cause

      while cause
        causes << cause.message
        cause = cause.cause
      end

      [error.message, error.full_message(highlight: false), error.inspect, *causes]
    end
  end
end
