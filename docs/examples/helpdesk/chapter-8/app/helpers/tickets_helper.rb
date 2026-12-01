module TicketsHelper
  def suggest_reply_label(ticket)
    ticket.suggested_replies.any? ? "Suggest another reply" : "Suggest a reply"
  end
end
