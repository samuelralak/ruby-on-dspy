# frozen_string_literal: true

# Describes the damage a customer's photo shows.
class DescribeDamage < DSPyRb::Signature
  instructions "Describe the damage the customer's photo shows."

  input :photo, DSPyRb::Types::Image

  output :damage, String
end

describe = DSPyRb::Predict[DescribeDamage]

describe.call(photo: DSPyRb::Image["https://example.com/photos/4521.jpg"])
