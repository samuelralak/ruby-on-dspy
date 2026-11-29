# frozen_string_literal: true

module Support
  # An evaluate on a host that asks Ruby's metric about every example, each prediction's answer "ok".
  module EvaluatingHost
    def self.included(group)
      group.let(:host) { Support.evaluating_host }

      group.let(:devset) do
        [
          DSPyRb::Example[question: "First?", answer: "ok"].with_inputs(:question),
          DSPyRb::Example[question: "Second?", answer: "no"].with_inputs(:question)
        ]
      end

      group.around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }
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
