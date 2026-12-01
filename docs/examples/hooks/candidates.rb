# frozen_string_literal: true

# A job's budget, holding an estimate for each candidate a call asks for.
class JobBudget
  def reserve(pending)
    estimate = ESTIMATE * pending.n

    @lock.synchronize do
      raise Exceeded, "over this job's budget for model calls" if available < estimate

      @reservations[pending.id] = estimate
    end
  end
end
