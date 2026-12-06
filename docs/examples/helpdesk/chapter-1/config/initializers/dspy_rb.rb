DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-6-luna", reasoning_effort: "none"]
  config.env = { "OPENAI_API_KEY" => Rails.application.credentials.openai_api_key }.compact
end
