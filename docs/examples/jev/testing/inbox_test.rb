# frozen_string_literal: true

require "minitest/autorun"

# Jev's answers about a customer's message, scripted on a DummyLM: one for each question ReadThread asks.
def answered(wants_refund:, fits_a_team: 0.9, says_leaving: 0.05)
  answer = {
    wants_refund: { noul: wants_refund },
    fits_a_team: { noul: fits_a_team },
    team: { probabilities: { deliveries: 0.1, accounts: 0.1, products: 0.8 }, confidence: 0.7 },
    frustration: { probabilities: { "0" => 1 - says_leaving, "1" => 0.0, "2" => says_leaving }, confidence: 0.7 }
  }
  thread = [{ "from" => "customer", "text" => "I was charged twice." }]

  DSPyRb::Predict[Inbox::ReadThread].call(thread:, lm: DSPyRb::DummyLM[[answer]])
end

# The route for scripted answers, with the charges question asked only when a double charge is possible.
def routed(charges, wants_refund:, charged_twice: 0.01, fits_a_team: 0.9)
  result = answered(wants_refund:, fits_a_team:)
  charged = DSPyRb::DummyLM[[{ charged_twice: { noul: charged_twice } }]]

  return Inbox.route(result) unless Inbox.double_charge_possible?(charges)

  Inbox.route(result, DSPyRb::Predict[Inbox::ReadCharges].call(charges:, lm: charged))
end

describe Inbox do
  let(:card) { { "amount" => "$40.00", "status" => "paid", "description" => "Card payment" } }

  it "refunds at once a double charge Jev is sure of, when the customer asks" do
    assert_equal :refund_now, routed([card, card], wants_refund: 0.9, charged_twice: 0.99)
  end

  it "checks the charges, never refunds, when Jev is unsure of a double charge" do
    assert_equal :check_charges, routed([card, card], wants_refund: 0.9, charged_twice: 0.8)
  end

  it "checks a sure double charge nobody asks back, never refunds it" do
    assert_equal :check_charges, routed([card, card], wants_refund: 0.05, charged_twice: 0.99)
  end

  it "never refunds an order twice" do
    refunded = [card, card.merge("status" => "refunded")]

    assert_equal :refunds_team, routed(refunded, wants_refund: 0.9, charged_twice: 0.99)
  end

  it "sends a message no team fits to general support, whichever team Jev picked" do
    assert_equal :general_support, routed([], wants_refund: 0.01, fits_a_team: 0.1)
  end

  it "sends a message a team fits to that team" do
    assert_equal :products, routed([], wants_refund: 0.01)
  end

  it "gives a senior agent a customer who may leave, at any real chance" do
    assert Inbox.senior_agent?(answered(wants_refund: 0.01, says_leaving: 0.25))
    refute Inbox.senior_agent?(answered(wants_refund: 0.01, says_leaving: 0.1))
  end
end
