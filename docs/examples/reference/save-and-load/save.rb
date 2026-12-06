# frozen_string_literal: true

require "tmpdir"

charged_twice = DSPyRb::Example[
  subject: "Charged twice",
  body: "I was charged twice for order 4417.",
  category: "billing",
  urgent: true
].with_inputs(:subject, :body)

triage = DSPyRb::Predict[TriageTicket, demos: [charged_twice]]

Dir.mktmpdir do |folder|
  path = File.join(folder, "triage.json")

  triage.save(path)
  puts File.read(path)

  loaded = DSPyRb::Predict[TriageTicket].load(path)

  p loaded.demos.map(&:subject)
end
