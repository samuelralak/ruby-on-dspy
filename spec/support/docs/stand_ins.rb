# frozen_string_literal: true

require_relative "active_job"
require_relative "active_support"
require_relative "open_telemetry"
require_relative "rails"
require_relative "records"

module Docs
  # What a page's code uses that this repo holds none of, a framework, a service or an app's records, by its names.
  STAND_INS = {
    ActiveJob: Docs::ActiveJob,
    ActiveSupport: Docs::ActiveSupport,
    OpenTelemetry: Docs::OpenTelemetry,
    Rails: Docs::Rails,
    Account: Docs::Records::Account
  }.freeze
end
