# frozen_string_literal: true

require "tmpdir"

p DSPyRb::Image["https://example.com/photos/4521.jpg"]
p DSPyRb::Audio.from_array([0.0, 0.5, 0.0, -0.5], sampling_rate: 16_000)

Dir.mktmpdir do |folder|
  path = File.join(folder, "receipt.txt")

  File.write(path, "Order 4521: one mug")
  p DSPyRb::Types::File.from_path(path)
end
