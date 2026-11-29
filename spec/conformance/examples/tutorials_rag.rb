# frozen_string_literal: true

# Copied and translated from DSPy's docs under DSPy's MIT licence, whose notice is spec/conformance/LICENSE-DSPy.

module Conformance
  module Examples
    # tutorials/rag: the RAG tutorial's data, its split, one SemanticF1 score and the evaluate of a ChainOfThought.
    class TutorialsRag
      include Translation

      attr_reader :score

      def block7
        @cot = DSPyRb::ChainOfThought["question -> response"]

        show @cot.call(question: "should curly braces appear on their own line?")
      end

      # As its swap stands in: the file conformance:fetch downloaded.
      def block8
        @data = File.foreach(fetched("ragqa_arena_tech_examples.jsonl")).map { JSON.parse(_1, symbolize_names: true) }
      end

      def block10
        @data = @data.map { DSPyRb::Example[**_1].with_inputs(:question) }
        @example = @data[2]

        show @example
      end

      def block11
        @data = DSPyRb::PythonRandom[0].shuffle(@data)
        @trainset = @data[0...200]
        @devset = @data[200...500]
        @testset = @data[500...1000]

        show [@trainset.size, @devset.size, @testset.size]
      end

      # DSPy's SemanticF1 gives a Prediction (dspy/evaluate/auto_evaluation.py:62), which has __float__
      # (dspy/primitives/prediction.py:53) but no __format__, so no float format takes it, in Python or Ruby.
      def block12
        @metric = DSPyRb::Metric.semantic_f1(decompositional: true)
        pred = @cot.call(**@example.inputs.to_h)

        @score = @metric.call(@example, pred)

        show "Question: \t #{@example.question}\n"
        show "Gold Response: \t #{@example.response}\n"
        show "Predicted Response: \t #{pred.response}\n"
        show "Semantic F1 Score: #{format("%.2f", score)}"
      end

      def block14
        options = { num_threads: 24, display_progress: true, display_table: 2 }
        evaluate = DSPyRb::Evaluate[devset: @devset, metric: @metric, **options]

        show evaluate.call(@cot)
      end
    end
  end

  module Cases
    RAG_DATA = "https://huggingface.co/dspy/cache/resolve/main/ragqa_arena_tech_examples.jsonl"

    # #8 downloads and opens the file; the fetch has downloaded it once, into the folder both sides read it from.
    RAG_SWAP = Swap.new(
      block: "tutorials/rag#8",
      python: <<~PYTHON,
        import orjson

        with open("ragqa_arena_tech_examples.jsonl") as f:
            data = [orjson.loads(line) for line in f]
      PYTHON
      because: "conformance:fetch downloads the file once, as DSPy's download would, so no run uses the network"
    )

    # The judge's recall and precision, so the score is no zero.
    JUDGED = [{ match: "recall", fields: { recall: 1.0, precision: 0.5 } }].freeze

    # What every case of the page reads, and what stands in for its download.
    READ = { translation: Examples::TutorialsRag, data: [RAG_DATA], swaps: [RAG_SWAP] }.freeze

    # #12's print of its score, as written (see block12), and so each case whose chain runs it.
    BROKEN = { "tutorials/rag#12" => "TypeError" }.freeze

    TUTORIALS_RAG = [
      *%w[tutorials/rag#10 tutorials/rag#11].map { Case.new(example: _1, outcomes: ["shown"], **READ) },
      Case.new(
        example: "tutorials/rag#12",
        outcomes: %w[shown score],
        script: JUDGED,
        raises: BROKEN,
        live: true,
        **READ
      ),
      Case.new(
        example: "tutorials/rag#14",
        outcomes: ["shown"],
        script: JUDGED,
        raises: BROKEN,
        concurrent: true,
        live: true,
        **READ
      )
    ].freeze
  end
end
