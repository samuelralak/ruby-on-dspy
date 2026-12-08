# frozen_string_literal: true

# part: unchanged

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

  # part: unchanged

  FitsATeam = DSPyRb::Types::Noul[
    true => "Asks about an order or parcel, signing in or their details, or how one of our items works or suits them",
    false => "About a payment, the shop as a business, or something we don't sell"
  ]

  Team = DSPyRb::Types::Choice[
    "deliveries" => "Where an order is, or a parcel that is late or lost",
    "accounts" => "Signing in, passwords, or account details",
    "products" => "How one of our items works, or whether it suits the customer"
  ]

  # part: frustration

  Frustration = DSPyRb::Types::Score[
    "States the problem and asks for help",
    "Complains about the trouble it has caused",
    "Says they will cancel or shop elsewhere"
  ]

  # part: unchanged

  # A customer's message to the shop, as Jev reads it.
  class ReadMessage < DSPyRb::Signature
    instructions "A customer's message to an online shop's support team."

    input :message, String, desc: "The customer's message, as they wrote it"

    output :wants_refund, WantsRefund, desc: "Does the customer ask for their money back in `inputs.message`?"
  end

  # part: thread

  # A conversation with a customer, as Jev reads it.
  class ReadThread < DSPyRb::Signature
    instructions "A conversation between a customer and an online shop's support team, oldest message first."

    input :thread,
          DSPyRb::Types::List[DSPyRb::Types::Dict[String, String]],
          desc: "Each message's sender, customer or support, and its text"

    output :wants_refund,
           WantsRefund,
           desc: "Does the customer ask for their money back in their latest message in `inputs.thread`?"

    output :fits_a_team,
           FitsATeam,
           desc: "Is the customer's latest message in `inputs.thread` about a delivery, their account or our items?"

    output :team, Team, desc: "Which team should answer the customer's latest message in `inputs.thread`?"

    output :frustration, Frustration, desc: "How frustrated is the customer in `inputs.thread`?"
  end

  # part: unchanged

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

  # A refund can't be undone, and a wrong one loses the whole charge: refund only when Jev is very sure.
  REFUND_NOW = 0.95

  # A check is cheap, and a missed double charge costs more: check at any real chance.
  CHECK_CHARGES = 0.2

  # A request sent to the wrong person is just passed on: more likely than not is enough.
  ASKS = 0.5

  # part: unchanged

  # Sending to the wrong team can be undone, since that team passes it on: a clear yes is enough.
  TEAM = 0.7

  # part: threshold

  SAYS_LEAVING = 2

  # Losing a customer costs far more than a senior agent's time: act at any real chance.
  SENIOR_AGENT = 0.2

  # part: unchanged

  def self.route(result, charges_result = nil)
    asks = result[:wants_refund].probability >= ASKS

    # No answer about the charges means your code ruled out a double charge: 0 skips the first two rows.
    charged_twice = charges_result ? charges_result[:charged_twice].probability : 0

    return :refund_now if asks && charged_twice >= REFUND_NOW
    return :check_charges if charged_twice >= CHECK_CHARGES
    return :refunds_team if asks
    return result[:team].value.to_sym if team_fits?(result)

    :general_support
  end

  # part: rule

  def self.senior_agent?(result)
    result[:frustration].probabilities[SAYS_LEAVING] >= SENIOR_AGENT
  end

  # part: unchanged

  # Whether a team fits and Jev clearly picked one: both probabilities reach TEAM.
  def self.team_fits?(result)
    team = result[:team]

    result[:fits_a_team].probability >= TEAM && team.probabilities[team.value] >= TEAM
  end

  # part: unchanged

  # Whether a double charge is possible: two paid charges of the same amount, and no refund on the order.
  def self.double_charge_possible?(charges)
    amounts = charges.select { _1["status"] == "paid" }.map { _1["amount"] }

    amounts.uniq.size < amounts.size && charges.none? { _1["status"] == "refunded" }
  end
end
