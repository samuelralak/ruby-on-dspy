module Metrics::Triage
  def self.call(example, prediction)
    example.category == prediction.category && example.urgent == prediction.urgent
  end
end
