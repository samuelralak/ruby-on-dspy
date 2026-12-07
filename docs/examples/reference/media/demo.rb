# frozen_string_literal: true

cracked = DSPyRb::Example[
  photo: DSPyRb::Image["https://example.com/photos/4417.jpg"],
  damage: "The mug's handle is cracked."
]
describe = DSPyRb::Predict[DescribeDamage, demos: [cracked]]

result = describe.call(photo: DSPyRb::Image["https://example.com/photos/4521.jpg"])

result.spend.calls.first.messages[1..2].each { puts "#{_1.role}: #{_1.text}" }
