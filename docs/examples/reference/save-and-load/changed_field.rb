# frozen_string_literal: true

require "tmpdir"

Dir.mktmpdir do |folder|
  path = File.join(folder, "triage.json")

  DSPyRb::Predict[TriageTicket].save(path)
  DSPyRb::Predict["subject, body -> category, urgent"].load(path)
rescue DSPyRb::StateError => e
  puts e.message
end
