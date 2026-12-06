# frozen_string_literal: true

DSPyRb.configure do |config|
  config.env = {
    "LITELLM_LOCAL_MODEL_COST_MAP" => "False",
    "LITELLM_MODEL_COST_MAP_URL" => "file://#{File.expand_path("prices.json", __dir__)}"
  }
end
