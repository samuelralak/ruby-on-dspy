# frozen_string_literal: true

result = DSPyRb::Prediction[contact: Contact.new(name: "Ana Lima", email: "ana@example.com")]

p result.to_h

case result
in { contact: Contact => contact } then puts "Reply to #{contact.email}"
end
