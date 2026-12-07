# frozen_string_literal: true

strict = DSPyRb::Predict[AssessTicket].with_fields(urgent: { threshold: 0.9 })
result = strict.call(ticket: "Checkout is slow today, but orders still go through.")

p result[:urgent]
p strict.fields
