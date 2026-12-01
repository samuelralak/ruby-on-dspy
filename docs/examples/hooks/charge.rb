# frozen_string_literal: true

# A job's budget, charging a call of unknown cost its reservation.
class JobBudget
  def settle(call)
    @lock.synchronize do
      @charges[call.id] = charge(call, @reservations.delete(call.id))
    end
  end

  private

  def charge(call, reserved)
    call.cost&.to_d || reserved
  end
end
