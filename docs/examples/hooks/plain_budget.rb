# frozen_string_literal: true

require "bigdecimal/util"

# A job's budget for model calls, in US dollars.
class JobBudget
  class Exceeded < StandardError; end

  ESTIMATE = BigDecimal("0.01")

  def initialize(limit:)
    @limit = limit
    @reservations = {}
    @charges = {}
    @lock = Mutex.new
  end

  def reserve(pending)
    @lock.synchronize do
      raise Exceeded, "over this job's budget for model calls" if available < ESTIMATE

      @reservations[pending.id] = ESTIMATE
    end
  end

  def settle(call)
    @lock.synchronize do
      @reservations.delete(call.id)
      @charges[call.id] = call.cost.to_d
    end
  end

  def left
    @lock.synchronize { available }
  end

  private

  def available
    @limit - @charges.values.sum - @reservations.values.sum
  end
end
