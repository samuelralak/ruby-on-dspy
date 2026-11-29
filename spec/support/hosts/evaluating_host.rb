# frozen_string_literal: true

module Support
  # An evaluate on a host that asks Ruby's metric about every example, each prediction's answer "ok".
  module EvaluatingHost
    # How DSPy's Evaluate fails for an empty devset.
    EMPTY = { ancestry: %w[ValueError Exception BaseException], message: "devset is empty", retryable: false }.freeze

    # The outputs a host's evaluate gives for every example, and the result a built-in metric scores for each.
    OK = { answer: "ok" }.freeze
    RESULT = { prediction: OK, score: { value: true } }.freeze

    class << self
      def included(group)
        group.let(:host) { EvaluatingHost.host }

        group.let(:devset) do
          [
            DSPyRb::Example[question: "First?", answer: "ok"].with_inputs(:question),
            DSPyRb::Example[question: "Second?", answer: "no"].with_inputs(:question)
          ]
        end

        group.around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }
      end

      # A host whose evaluate makes one model call, then asks Ruby's metric about every example at once, each
      # prediction's answer "ok", and answers with the scores Ruby gave; a call made within a metric it answers at once.
      def host
        answers = {}

        Host.new { |request| evaluating(request, answers) }
      end

      private

      def evaluating(request, answers)
        case request[:kind]
        when "evaluate" then asking_metric(request, answers)
        when "returned", "raised" then evaluated(request, answers)
        else Support.answer(request)
        end
      end

      def asking_metric(request, answers)
        id = request[:id]
        devset = request[:devset]

        return { id:, kind: "failed", error: EMPTY } if devset.empty?
        return { id:, kind: "evaluated", score: 100.0, results: devset.map { RESULT } } if request.dig(:metric, :name)

        answers[:evaluate] = request

        asked = devset.each_with_index.map do |example, index|
          { id: 101 + index, kind: "metric", request: id, example:, prediction: OK }
        end

        [{ id:, kind: "progress", call: Support.model_call(request) }, *asked]
      end

      # Once every example is scored: each score as Ruby gave it, a raised one failing its row, summed as DSPy sums.
      def evaluated(answer, answers)
        answers[answer[:id]] = answer
        evaluate = answers[:evaluate]
        answered = evaluate[:devset].each_index.map { answers[101 + _1] }

        return if answered.include?(nil)

        results = answered.map { result(_1) }

        { id: evaluate[:id], kind: "evaluated", score: percentage(results), results: }
      end

      def result(answer)
        return { prediction: {}, score: { value: 0 } } if answer[:kind] == "raised"

        { prediction: OK, score: answer.slice(:value, :prediction) }
      end

      def percentage(results)
        (100 * results.sum { points(_1[:score]) }.to_f / results.size).round(2)
      end

      # A score as a number: Python counts true as 1, and a prediction by its score.
      def points(score)
        { true => 1, false => 0 }.fetch(score.fetch(:value) { score[:prediction][:score] }) { _1 }
      end
    end

    def scored(example, prediction)
      example[:answer] == prediction.answer ? 1 : 0
    end

    def asked(kind)
      host.requests.size.times.map { host.requests.pop }.select { _1[:kind] == kind }
    end

    def predict
      DSPyRb::Predict["question -> answer"]
    end
  end
end
