# frozen_string_literal: true

extract = DSPyRb::Predict[ExtractContact]
result = extract.call(message: "Hi, Ana Lima here. My order never came. Please reply to ana@example.com.")

p result.contact
puts result.contact.email
