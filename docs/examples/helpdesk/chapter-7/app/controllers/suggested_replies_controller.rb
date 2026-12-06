class SuggestedRepliesController < ApplicationController
  def create
    ticket = Ticket.find(params.expect(:ticket_id))
    ticket.suggest_reply

    redirect_to ticket, notice: "Reply suggested."
  end
end
