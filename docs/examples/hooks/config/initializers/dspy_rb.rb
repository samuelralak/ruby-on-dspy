DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-4.1-mini"]
  config.env = { "OPENAI_API_KEY" => Rails.application.credentials.openai_api_key }.compact
  config.before_call = ->(_pending) { raise "model calls run only inside a job" }
end
