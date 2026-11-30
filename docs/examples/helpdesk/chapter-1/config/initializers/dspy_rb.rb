DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-4.1-mini"]

  api_key = Rails.application.credentials.openai_api_key || ENV["OPENAI_API_KEY"]

  # Only model calls need the key, so the app also boots without one.
  config.env = { "OPENAI_API_KEY" => api_key } if api_key
end
