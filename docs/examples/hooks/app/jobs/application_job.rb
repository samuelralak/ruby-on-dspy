class ApplicationJob < ActiveJob::Base
  discard_on JobBudget::Exceeded

  around_perform do |job, perform|
    budget = JobBudget.new(limit: job.model_call_budget)

    DSPyRb.context(before_call: budget.method(:reserve), on_call: budget.method(:settle), &perform)
  end

  def model_call_budget
    "0.05".to_d
  end
end
