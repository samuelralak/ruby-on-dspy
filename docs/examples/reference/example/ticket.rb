# frozen_string_literal: true

ticket = DSPyRb::Example[
  subject: "Delete my account",
  body: "Please delete my account and everything you hold about me.",
  category: "account",
  urgent: false
].with_inputs(:subject, :body)

p ticket.inputs.to_h
p ticket.labels.to_h
