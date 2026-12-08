# frozen_string_literal: true

strict = DSPyRb::Predict[AssessTicket].with_fields(urgent: { threshold: 0.9 })
result = strict.call(ticket: "Checkout keeps timing out for me. I got through once after several tries, but not since.")

puts "urgent: #{result[:urgent].value}, probability #{result[:urgent].probability}"
p strict.fields
