# frozen_string_literal: true

result = DSPyRb::Prediction[category: "billing", urgent: true]

case result
in { category: "billing", urgent: true } then puts "Billing, reply today"
in { category: "billing" } then puts "Billing"
end
