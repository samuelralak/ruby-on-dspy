# frozen_string_literal: true

haiku = DSPyRb::LM["anthropic/claude-haiku-5-5", prompt_cache: { mode: "auto" }]
reply = DSPyRb::Predict["ticket -> reply", instructions: REFUND_POLICY, lm: haiku]

tickets = [
  "I was charged twice for order 4521.",
  "My mug arrived broken. Can I get my money back?"
]

tickets.each do |ticket|
  usage = reply.call(ticket:).spend.calls.first.usage

  puts "read #{usage.cached_tokens}, wrote #{usage.cache_creation_tokens}"
end
