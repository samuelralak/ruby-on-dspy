module TicketsHelper
  def suggest_reply_label(ticket)
    ticket.suggested_replies.any? ? "Suggest another reply" : "Suggest a reply"
  end

  def dollars(nanos)
    nanos ? number_to_currency(nanos.to_d / LedgerEntry::NANOS_PER_DOLLAR, precision: 6) : "unknown"
  end
end
