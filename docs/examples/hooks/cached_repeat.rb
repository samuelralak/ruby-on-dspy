# frozen_string_literal: true

# A job's budget, charging nothing for a call DSPy's cache answered.
class JobBudget
  ZERO = BigDecimal("0")

  private

  def charge(call, reserved)
    return ZERO if call.cache_hit

    call.cost&.to_d || reserved
  end
end
