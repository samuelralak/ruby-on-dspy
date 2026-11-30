# frozen_string_literal: true

# Every job runs inside a budget of its own, whichever queue adapter runs it.
class ApplicationJob < ActiveJob::Base
  around_perform do |job, perform|
    budget = JobBudget.new(job.model_call_budget)

    DSPyRb.context(before_call: budget.method(:reserve), on_call: budget.method(:settle), &perform)
  end

  def model_call_budget
    "0.05".to_d
  end
end
