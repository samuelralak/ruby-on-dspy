# frozen_string_literal: true

# part: questions

# The support inbox: its questions for Jev, the thresholds it reads their answers against, and what it does.
module Inbox
  WantsRefund = DSPyRb::Types::Noul[
    true => "Asks us to give back money they paid",
    false => "Asks a question about our refund policy, or tells us about a problem without asking for money back"
  ]

  ChargedTwice = DSPyRb::Types::Noul[
    true => "Two of the charges are one payment, taken twice",
    false => "One payment, different payments, or a payment beside a pending hold or a declined attempt"
  ]

  # A customer's message to the shop, as Jev reads it.
  class ReadMessage < DSPyRb::Signature
    instructions "A customer's message to an online shop's support team."

    input :message, String, desc: "The customer's message, as they wrote it"

    output :wants_refund, WantsRefund, desc: "Does the customer ask for their money back in `inputs.message`?"
  end

  # The charges on the order a message names, as Jev reads them, with nothing else in the state.
  class ReadCharges < DSPyRb::Signature
    instructions "The charges on one order, from an online shop's payment records."

    input :charges,
          DSPyRb::Types::List[DSPyRb::Types::Dict[String, String]],
          desc: "Each charge's amount, status and description"

    output :charged_twice,
           ChargedTwice,
           desc: "Do the charges in `inputs.charges` show the same payment taken twice?"
  end

  # part: thresholds

  # A refund can't be undone, and a wrong one loses the whole charge: refund only when Jev is very sure.
  REFUND_NOW = 0.95

  # A check is cheap, and a missed double charge costs more: check at any real chance.
  CHECK_CHARGES = 0.2

  # A request sent to the wrong person is just passed on: more likely than not is enough.
  ASKS = 0.5

  # part: rule

  def self.route(result, charges_result = nil)
    asks = result[:wants_refund].probability >= ASKS

    # No answer about the charges means your code ruled out a double charge: 0 skips the first two rows.
    charged_twice = charges_result ? charges_result[:charged_twice].probability : 0

    return :refund_now if asks && charged_twice >= REFUND_NOW
    return :check_charges if charged_twice >= CHECK_CHARGES
    return :refunds_team if asks

    :general_support
  end

  # Whether a double charge is possible: two paid charges of the same amount, and no refund on the order.
  def self.double_charge_possible?(charges)
    amounts = charges.select { _1["status"] == "paid" }.map { _1["amount"] }

    amounts.uniq.size < amounts.size && charges.none? { _1["status"] == "refunded" }
  end
end
