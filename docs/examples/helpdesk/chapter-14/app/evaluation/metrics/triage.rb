module Metrics::Triage
  def self.call(example, prediction, trace = nil)
    example.category == prediction.category && example.urgent == prediction.urgent
  end
end
