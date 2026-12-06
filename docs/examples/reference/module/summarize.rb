# frozen_string_literal: true

# Sums up a support ticket.
class Summarize < DSPyRb::Module
  def initialize
    super

    @summarize = DSPyRb::Predict["ticket -> summary"]
  end

  def forward(ticket:)
    @summarize.call(ticket:)
  end
end

result = Summarize.new.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")

puts result.summary
