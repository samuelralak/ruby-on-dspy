# frozen_string_literal: true

half_credit = lambda do |example, prediction|
  matches = [example.category == prediction.category, example.urgent == prediction.urgent]

  matches.count(true) / 2.0
end

ticket = DSPyRb::Example[
  subject: "Delete my account",
  body: "Please delete my account and everything you hold about me.",
  category: "account",
  urgent: false
].with_inputs(:subject, :body)

p half_credit.call(ticket, DSPyRb::Prediction[category: "account", urgent: true])
