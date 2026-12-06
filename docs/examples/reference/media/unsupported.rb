# frozen_string_literal: true

photo = DSPyRb::Image["https://example.com/photos/4521.jpg"]

begin
  DSPyRb::Example[photo:, damage: "The handle is cracked."]
rescue DSPyRb::Error => e
  puts e.message
end
