DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-4.1-mini"]

  api_key = Rails.application.credentials.openai_api_key

  # Hand DSPy the key from credentials; a key in the environment reaches it as it is.
  config.env = { "OPENAI_API_KEY" => api_key } if api_key
end
