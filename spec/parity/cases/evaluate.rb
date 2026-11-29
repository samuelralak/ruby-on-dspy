# frozen_string_literal: true

module Parity
  module Cases
    EVALUATED = [Run.new(inputs: {})].freeze
    OTHER = "gave other outcomes"
    CAPITAL = [{ fields: { reasoning: "It is the capital.", answer: "Paris" } }].freeze

    # A case whose one run evaluates under the chat adapter, its calls made at once.
    def self.evaluated(**)
      Case.new(runs: EVALUATED, adapter: DSPyRb::Adapter.chat, at_once: true, **)
    end

    # Exact answers, over the first two capitals.
    def self.evaluating(program, metric = ->(example, prediction) { example[:answer] == prediction.answer }, **options)
      -> { Programs::Evaluated.new(program.call, DSPyRb::Evaluate[devset: Programs::CAPITALS.first(2), metric:, **options]) }
    end

    # Evaluate: a Ruby metric on DSPy's workers with DSPy's two sets of options, SemanticF1's judge, a raising metric,
    # max_errors, a Prediction for a score, a Ruby judge whose calls count, a ReAct, and a Ruby Module called back.
    EVALUATE = [
      evaluated(
        name: "a ChainOfThought evaluated with a Ruby metric, made with 8 workers and called with 4",
        reference: "evaluate.overridden",
        program: -> { Programs.overridden },
        script: CAPITAL,
        controls: [
          Control.new(name: "the metric's name changed", reference: "evaluate.renamed", differs: OTHER),
          Control.new(name: "the call's num_threads dropped", reference: "evaluate.dropped", differs: OTHER)
        ]
      ),
      evaluated(
        name: "SemanticF1 as the metric, its judge's bodies DSPy's own",
        reference: "evaluate.semantic_f1",
        program: lambda do
          evaluate = DSPyRb::Evaluate[devset: Programs::RESPONSES, metric: DSPyRb::Metric.semantic_f1]

          Programs::Evaluated.new(DSPyRb::Predict["question -> response"], evaluate)
        end,
        script: [
          { match: "recall", fields: { reasoning: "Both name it.", recall: 1.0, precision: 0.5 } },
          { fields: { response: "Paris" } }
        ],
        judges: ["SemanticF1.module.predict"]
      ),
      evaluated(
        name: "a metric raising on one row, which scores failure_score",
        reference: "evaluate.raising",
        program: evaluating(
          -> { DSPyRb::Predict["question -> answer"] },
          ->(example, _) { example[:answer] == "Rome" ? raise(ArgumentError, "no verdict") : 1 },
          failure_score: 0.25
        ),
        script: ANSWERED,
        warns: ["Error for Example("]
      ),
      evaluated(
        name: "max_errors reached, which ends the evaluate",
        reference: "evaluate.max_errors",
        program: evaluating(
          -> { DSPyRb::Predict["question -> answer"] },
          ->(*) { raise ArgumentError, "no verdict" },
          num_threads: 1,
          max_errors: 1
        ),
        script: ANSWERED,
        warns: ["Error for Example(", "Execution cancelled due to errors or interruption."]
      ),
      evaluated(
        name: "a metric's Prediction, with a score and feedback",
        reference: "evaluate.feedback",
        program: evaluating(
          -> { DSPyRb::Predict["question -> answer"] },
          ->(*) { DSPyRb::Prediction[score: 0.5, feedback: "half right"] }
        ),
        script: ANSWERED
      ),
      evaluated(
        name: "a Ruby metric's own judge, its calls counted in the result",
        reference: "evaluate.judge",
        program: evaluating(
          -> { Programs::Single.new },
          lambda do |example, prediction|
            Programs::JUDGE.call(question: example[:question], answer: prediction.answer).verdict == "yes"
          end
        ),
        script: [{ match: "verdict", fields: { verdict: "yes" } }, { fields: { answer: "Paris" } }],
        judges: [nil]
      ),
      evaluated(
        name: "a ReAct over a Ruby tool evaluated with a Ruby metric",
        reference: "evaluate.react",
        program: evaluating(-> { Programs.react(Programs::GetWeather) }),
        script: [turn([{ name: "submit", args: { answer: "Paris" } }], match: "Sunny in Paris"), turn(WEATHER_CALL)]
      ),
      evaluated(
        name: "a Ruby Module evaluated, called back on each example",
        reference: "evaluate.module",
        program: evaluating(-> { Programs::TwoStep.new }),
        script: [
          { match: "passages", fields: { reasoning: "The passages say so.", answer: "Paris" } },
          { fields: { query: "tides" } }
        ]
      )
    ].freeze
  end
end
