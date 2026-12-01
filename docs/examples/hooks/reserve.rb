# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
ticket = "Hi, I was charged twice for order 4521. Please refund one of the charges."
limit = 0.05
estimate = 0.01
held = {}
spent = 0
lock = Mutex.new

reserve = lambda do |pending|
  lock.synchronize do
    raise "over this job's budget" if spent + held.values.sum + estimate > limit

    held[pending.id] = estimate
  end
end

settle = lambda do |call|
  lock.synchronize do
    reserved = held.delete(call.id)
    spent += call.cache_hit ? 0 : call.cost || reserved
  end
end

DSPyRb.context(before_call: reserve, on_call: settle) do
  summarize.call(ticket:)
end

puts spent
