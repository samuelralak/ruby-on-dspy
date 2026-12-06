# frozen_string_literal: true

require "tmpdir"

answer = DSPyRb::Predict["question -> answer", instructions: "Answer in one word."]

Dir.mktmpdir do |folder|
  path = File.join(folder, "answer.json")

  answer.save(path)
  puts DSPyRb::Predict["question -> answer"].load(path).instruction
end
