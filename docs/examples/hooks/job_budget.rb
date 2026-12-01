# frozen_string_literal: true

require "bigdecimal/util"

# A job's budget for model calls, in US dollars.
class JobBudget
  class Exceeded < StandardError; end

  ESTIMATE = BigDecimal("0.01")
  ZERO = BigDecimal("0")

  def initialize(limit:)
    @limit = limit
    @reservations = {}
    @charges = {}
    @lock = Mutex.new
  end

  def reserve(pending)
    estimate = ESTIMATE * pending.n

    @lock.synchronize do
      raise Exceeded, "over this job's budget for model calls" if estimate > available

      @reservations[pending.id] = estimate
    end
  end

  def settle(call)
    @lock.synchronize do
      reserved = @reservations.delete(call.id)

      @charges[call.id] = charge(call, reserved) if reserved && call.outcome != "unsent"
    end
  end

  def left
    @lock.synchronize { available }
  end

  private

  def available
    @limit - @charges.values.sum - @reservations.values.sum
  end

  def charge(call, reserved)
    return ZERO if call.cache_hit

    call.cost&.to_d || reserved
  end
end
