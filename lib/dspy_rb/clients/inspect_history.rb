# frozen_string_literal: true

# DSPy's inspect_history (clients/base_lm.py:379) of the last `count` completed calls a prediction or an error spent.
module DSPyRb
  def self.inspect_history(spent, count = 1)
    spend = spent.is_a?(Prediction) ? spent.spend : spent

    unless spend.is_a?(Spend)
      raise Error, "DSPyRb.inspect_history reads a Prediction or a Spend, not #{Error.class_of(spent)}"
    end

    entries = spend.calls.select { _1.outcome == "completed" }.last(count).map { history_entry(_1.messages) }

    # Key-like text hidden, as a call's inspect hides it, since a printed history lands in logs.
    print(*entries.map { Secrets.hidden(_1) }, "\n\n\n\n")
  end

  # A call's messages as DSPy prints its history's entry, less its time (dspy/utils/inspect_history.py:68-99).
  def self.history_entry(messages)
    # Its replies are its last messages, one for each candidate.
    replied = messages.rindex { _1.role != "assistant" } + 1
    shown = messages.first(replied).map { "#{_1.role.capitalize} message:\n\n#{_1.text.strip}\n\n\n" }

    "\n\n\n\n#{shown.join}#{history_response(messages.drop(replied).map { _1.text.strip })}"
  end

  def self.history_response(said)
    others = " \t (and #{said.size - 1} other completions)\n" if said.size > 1

    "Response:\n\n#{said.first}\n\n#{others}"
  end

  private_class_method :history_entry, :history_response
end
